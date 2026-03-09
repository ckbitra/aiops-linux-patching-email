# IAM and Security

This document explains the IAM roles and security considerations for this project.

---

## IAM Roles

### 1. Lambda Execution Role

| Attribute | Value |
|-----------|-------|
| **Name** | `ai-patch-{env}-lambda-role` |
| **Used by** | Lambda function |

**Permissions**:

| Service | Action | Resource |
|---------|--------|----------|
| Bedrock | `bedrock:InvokeModel` | * |
| SSM | `ssm:StartAutomationExecution` | * |
| DynamoDB | `dynamodb:PutItem` | Decisions table |
| DynamoDB | `dynamodb:PutItem`, `GetItem`, `Query`, `DeleteItem` | cve_patch_failures, patch_executions tables |
| SNS | `sns:Publish` | Approval topic |
| EC2 | `ec2:DescribeInstances` | * (for circuit-breaker failure metadata) |
| CloudWatch Logs | `logs:CreateLogGroup`, `CreateLogStream`, `PutLogEvents` | * |

**Note**: The Lambda also needs `states:StartExecution` for Step Functions. The circuit-breaker requires DynamoDB read/write on the failure and execution tracking tables, plus EC2 describe for instance metadata.

---

### 2. Step Functions Execution Role

| Attribute | Value |
|-----------|-------|
| **Name** | `ai-patch-{env}-sf-role` |
| **Used by** | Step Functions state machine |

**Required permissions**:

| Service | Action | Purpose |
|---------|--------|---------|
| Lambda | `lambda:InvokeFunction` | Run SSM via Lambda when approved |

The Step Functions role must be able to invoke the Lambda function. Add an inline policy or managed policy if not configured in Terraform.

---

## Principle of Least Privilege

| Recommendation | Status |
|----------------|--------|
| Lambda: scope Bedrock/SSM to specific resources | Uses `*`; consider restricting by ARN |
| DynamoDB: PutItem only for decisions | ✓; circuit-breaker tables need Query, DeleteItem |
| SNS: Publish to specific topic only | ✓ Topic ARN |
| Step Functions: Invoke specific Lambda only | Should be scoped to Lambda ARN |

---

## Secrets and Credentials

| Item | Storage | Notes |
|------|---------|------|
| **Bedrock model** | Env var | No secrets; model ID/ARN |
| **Approver email** | Terraform variable | Not a secret |
| **AWS credentials** | IAM roles | No long-lived keys in code |

The project does not use hardcoded credentials. Lambda and Step Functions use IAM roles.

---

## Network Security

- **Lambda**: Runs in AWS-managed environment; no VPC configuration by default
- **SSM**: Requires instances to reach SSM endpoints (VPC endpoint or internet)
- **Bedrock**: Lambda calls Bedrock over AWS internal network

---

## Audit and Compliance

| Aspect | Mechanism |
|--------|------------|
| **AI decisions** | Stored in DynamoDB with timestamp |
| **Patch execution** | SSM execution history |
| **Lambda invocations** | CloudWatch Logs |
| **Step Functions** | Execution history in console |
