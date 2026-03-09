# Deployment Guide

This document explains how to deploy the AIOps Linux Patching project using Terraform.

---

## Prerequisites

See [prerequisites.md](prerequisites.md) for AWS account, services, and instance requirements.

**Required tools**:

- Terraform >= 1.5.0
- AWS CLI configured (or Terraform AWS provider credentials)

---

## Deployment Steps

### 1. Clone and Configure

```bash
cd aiops-linux-patching-email
```

### 2. Set Variables

Create `terraform.tfvars` or use environment variables:

```hcl
region         = "us-east-1"
environment    = "dev"
approver_email = "your-email@example.com"
bedrock_model_id = "arn:aws:bedrock:us-east-1:ACCOUNT:inference-profile/..."
```

### 3. Initialize Terraform

```bash
terraform init
```

### 4. Plan

```bash
terraform plan
```

### 5. Apply

```bash
terraform apply
```

---

## Post-Deployment

### 1. Confirm SNS Subscription

- Check the inbox for `approver_email`
- Click the confirmation link in the SNS subscription email

### 2. Add Environment Variables (if needed)

The Lambda may need `STATE_MACHINE_ARN` if not set by Terraform. Add it via:

- AWS Console → Lambda → Environment variables
- Or update `main.tf` to include:

```hcl
STATE_MACHINE_ARN = aws_sfn_state_machine.approval_sm.arn
```

### 3. Step Functions Template Variables

The ASL file uses `${aws_region}`, `${account_id}`, `${local.name_prefix}`. If these are not substituted, use `templatefile()` in Terraform:

```hcl
definition = templatefile("stepfunctions/approval_state_machine.asl.json", {
  aws_region  = var.region
  account_id  = data.aws_caller_identity.current.account_id
  name_prefix = local.name_prefix
})
```

### 4. Enable Inspector

Enable Inspector 2 and EC2 scanning in your account (not done by Terraform).

---

## Outputs

After deployment, Terraform outputs:

| Output | Description |
|--------|-------------|
| `lambda_function_name` | Lambda function name |
| `sns_topic_arn` | SNS topic ARN |
| `stepfunctions_state_machine_arn` | Step Functions ARN |
| `ssm_document_name` | SSM Automation document name |
| `eventbridge_rule_name` | EventBridge rule name (Inspector) |
| `ec2_stopped_rule_name` | EventBridge rule for EC2 stopped (circuit-breaker) |
| `cve_patch_failures_table_name` | DynamoDB table for CVE failures |
| `patch_executions_table_name` | DynamoDB table for patch tracking |

---

## Destroying

```bash
terraform destroy
```

---

## Troubleshooting

See [troubleshooting.md](troubleshooting.md) for common issues.
