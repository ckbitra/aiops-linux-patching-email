locals {
  name_prefix       = "ai-patch-${var.environment}"
  ssm_document_name = "AI-Patch-Automation-${var.environment}"
}

data "aws_caller_identity" "current" {}

########################################
# DynamoDB
########################################

resource "aws_dynamodb_table" "ai_patch_table" {
  name         = "${local.name_prefix}-decisions"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "cve_id"

  attribute {
    name = "cve_id"
    type = "S"
  }
}

# Circuit-breaker: stores CVE patch failures (CVE caused reboot failure)
resource "aws_dynamodb_table" "cve_patch_failures" {
  name         = "${local.name_prefix}-cve-patch-failures"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "cve_id"
  range_key    = "failed_at"

  attribute {
    name = "cve_id"
    type = "S"
  }
  attribute {
    name = "failed_at"
    type = "S"
  }
}

# Circuit-breaker: tracks patch executions for failure correlation
resource "aws_dynamodb_table" "patch_executions" {
  name         = "${local.name_prefix}-patch-executions"
  billing_mode = "PAY_PER_REQUEST"
  hash_key     = "instance_id"
  range_key    = "started_at"

  attribute {
    name = "instance_id"
    type = "S"
  }
  attribute {
    name = "started_at"
    type = "S"
  }
}

########################################
# Bedrock Inference Profile
########################################

#resource "aws_bedrock_inference_profile" "sonnet_profile" {
#  name = "${local.name_prefix}-sonnet-profile"

#  model_source {
#    copy_from = "anthropic.claude-sonnet-4-6"
#  }
#}

########################################
# SNS Topic for Approval
########################################

resource "aws_sns_topic" "approval_topic" {
  name = "${local.name_prefix}-approval-topic"
}

resource "aws_sns_topic_subscription" "approval_email" {
  topic_arn = aws_sns_topic.approval_topic.arn
  protocol  = "email"
  endpoint  = var.approver_email
}

########################################
# IAM Role for Lambda
########################################

resource "aws_iam_role" "lambda_role" {
  name = "${local.name_prefix}-lambda-role"

  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect    = "Allow",
      Principal = { Service = "lambda.amazonaws.com" },
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_iam_role_policy" "lambda_policy" {
  name = "${local.name_prefix}-lambda-policy"
  role = aws_iam_role.lambda_role.id

  policy = jsonencode({
    Version = "2012-10-17",
    Statement = [
      {
        Effect   = "Allow",
        Action   = ["bedrock:InvokeModel"],
        Resource = "*"
      },
      {
        Effect   = "Allow",
        Action   = ["ssm:StartAutomationExecution"],
        Resource = "*"
      },
      {
        Effect   = "Allow",
        Action   = ["dynamodb:PutItem"],
        Resource = aws_dynamodb_table.ai_patch_table.arn
      },
      {
        Effect = "Allow",
        Action = [
          "dynamodb:PutItem",
          "dynamodb:GetItem",
          "dynamodb:Query",
          "dynamodb:DeleteItem"
        ],
        Resource = [
          aws_dynamodb_table.cve_patch_failures.arn,
          "${aws_dynamodb_table.cve_patch_failures.arn}/index/*",
          aws_dynamodb_table.patch_executions.arn,
          "${aws_dynamodb_table.patch_executions.arn}/index/*"
        ]
      },
      {
        Effect   = "Allow",
        Action   = ["ec2:DescribeInstances"],
        Resource = "*"
      },
      {
        Effect   = "Allow",
        Action   = ["sns:Publish"],
        Resource = aws_sns_topic.approval_topic.arn
      },
      {
        Effect = "Allow",
        Action = [
          "logs:CreateLogGroup",
          "logs:CreateLogStream",
          "logs:PutLogEvents"
        ],
        Resource = "*"
      }
    ]
  })
}

################################
# Lambda Packaging
################################

data "archive_file" "lambda_zip" {
  type        = "zip"
  source_dir  = "${path.module}/lambda"
  output_path = "${path.module}/lambda.zip"
}

########################################
# Lambda for AI Patch Decision
########################################

resource "aws_lambda_function" "ai_patch_lambda" {
  function_name = "${local.name_prefix}-lambda"
  role          = aws_iam_role.lambda_role.arn
  handler       = "handler.lambda_handler"
  runtime       = "python3.12"
  #filename      = "lambda/lambda_function.zip"
  timeout = 30

  filename         = data.archive_file.lambda_zip.output_path
  source_code_hash = data.archive_file.lambda_zip.output_base64sha256

  environment {
    variables = {
      TABLE_NAME                = aws_dynamodb_table.ai_patch_table.name
      MODEL_ID                  = var.bedrock_model_id
      SSM_DOCUMENT_NAME         = local.ssm_document_name
      SNS_TOPIC_ARN             = aws_sns_topic.approval_topic.arn
      ENABLE_AUTO_EXECUTE       = "true"
      PATCH_FAILURES_TABLE      = aws_dynamodb_table.cve_patch_failures.name
      PATCH_EXECUTIONS_TABLE    = aws_dynamodb_table.patch_executions.name
      CVE_BLOCK_TTL_DAYS        = "7"
      PATCH_CORRELATION_MINUTES = "45"
      STATE_MACHINE_ARN         = aws_sfn_state_machine.approval_sm.arn
    }
  }
}

########################################
# EventBridge Rule for Inspector
########################################

resource "aws_cloudwatch_event_rule" "inspector_rule" {
  name        = "${local.name_prefix}-inspector-rule"
  description = "Trigger Lambda on Inspector findings"

  event_pattern = jsonencode({
    source = ["aws.inspector2"]
  })
}

resource "aws_cloudwatch_event_target" "lambda_target" {
  rule      = aws_cloudwatch_event_rule.inspector_rule.name
  target_id = "LambdaTarget"
  arn       = aws_lambda_function.ai_patch_lambda.arn
}

resource "aws_lambda_permission" "allow_eventbridge" {
  statement_id  = "AllowExecutionFromEventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ai_patch_lambda.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.inspector_rule.arn
}

########################################
# EventBridge Rule for EC2 Instance Stopped (Circuit-Breaker)
########################################

resource "aws_cloudwatch_event_rule" "ec2_stopped_rule" {
  name        = "${local.name_prefix}-ec2-stopped-rule"
  description = "Trigger Lambda when EC2 instance stops (circuit-breaker failure detection)"

  event_pattern = jsonencode({
    source      = ["aws.ec2"]
    detail-type = ["EC2 Instance State-change Notification"]
    detail = {
      state = ["stopped"]
    }
  })
}

resource "aws_cloudwatch_event_target" "ec2_stopped_target" {
  rule      = aws_cloudwatch_event_rule.ec2_stopped_rule.name
  target_id = "LambdaTarget"
  arn       = aws_lambda_function.ai_patch_lambda.arn
}

resource "aws_lambda_permission" "allow_ec2_eventbridge" {
  statement_id  = "AllowExecutionFromEC2EventBridge"
  action        = "lambda:InvokeFunction"
  function_name = aws_lambda_function.ai_patch_lambda.function_name
  principal     = "events.amazonaws.com"
  source_arn    = aws_cloudwatch_event_rule.ec2_stopped_rule.arn
}

########################################
# Step Functions State Machine (Approval Workflow)
########################################

resource "aws_iam_role" "sf_role" {
  name = "${local.name_prefix}-sf-role"
  assume_role_policy = jsonencode({
    Version = "2012-10-17",
    Statement = [{
      Effect    = "Allow",
      Principal = { Service = "states.amazonaws.com" },
      Action    = "sts:AssumeRole"
    }]
  })
}

resource "aws_sfn_state_machine" "approval_sm" {
  name     = "${local.name_prefix}-approval-sm"
  role_arn = aws_iam_role.sf_role.arn
  definition = templatefile("${path.module}/stepfunctions/approval_state_machine.asl.json", {
    aws_region  = var.region
    account_id  = data.aws_caller_identity.current.account_id
    name_prefix = local.name_prefix
  })
}

################################
# SSM Automation Document
################################

resource "aws_ssm_document" "ai_patch_doc" {
  name          = "AI-Patch-Automation-${var.environment}"
  document_type = "Automation"
  content       = file("${path.module}/ssm_document.json")
}