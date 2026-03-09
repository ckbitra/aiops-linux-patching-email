########################################
# Outputs
########################################

output "dynamodb_table_name" {
  description = "DynamoDB table storing patch decisions"
  value       = aws_dynamodb_table.ai_patch_table.name
}

#output "bedrock_inference_profile_arn" {
#  description = "ARN of the Bedrock Inference Profile (Claude Sonnet 4-6)"
#  value       = aws_bedrock_inference_profile.sonnet_profile.arn
#}

output "sns_topic_arn" {
  description = "SNS Topic ARN for patch approval emails"
  value       = aws_sns_topic.approval_topic.arn
}

output "sns_topic_subscription_id" {
  description = "SNS Subscription ID for approver email"
  value       = aws_sns_topic_subscription.approval_email.id
}

output "lambda_function_name" {
  description = "Name of the AI Patch Lambda function"
  value       = aws_lambda_function.ai_patch_lambda.function_name
}

output "lambda_function_arn" {
  description = "ARN of the AI Patch Lambda function"
  value       = aws_lambda_function.ai_patch_lambda.arn
}

output "eventbridge_rule_name" {
  description = "EventBridge rule name for Inspector triggers"
  value       = aws_cloudwatch_event_rule.inspector_rule.name
}

output "eventbridge_rule_arn" {
  description = "ARN of the EventBridge rule"
  value       = aws_cloudwatch_event_rule.inspector_rule.arn
}

output "stepfunctions_state_machine_name" {
  description = "Name of the Step Functions approval state machine"
  value       = aws_sfn_state_machine.approval_sm.name
}

output "stepfunctions_state_machine_arn" {
  description = "ARN of the Step Functions approval state machine"
  value       = aws_sfn_state_machine.approval_sm.arn
}

output "ssm_document_name" {
  description = "Name of the SSM Automation document"
  value       = aws_ssm_document.ai_patch_doc.name
}

output "ssm_document_arn" {
  description = "ARN of the SSM Automation document"
  value       = aws_ssm_document.ai_patch_doc.arn
}

output "cve_patch_failures_table_name" {
  description = "DynamoDB table for circuit-breaker CVE patch failures"
  value       = aws_dynamodb_table.cve_patch_failures.name
}

output "patch_executions_table_name" {
  description = "DynamoDB table for circuit-breaker patch execution tracking"
  value       = aws_dynamodb_table.patch_executions.name
}

output "ec2_stopped_rule_name" {
  description = "EventBridge rule for EC2 instance stopped (circuit-breaker)"
  value       = aws_cloudwatch_event_rule.ec2_stopped_rule.name
}