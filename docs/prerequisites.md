# Prerequisites for AIOps Linux Patching

This document lists what you need before deploying and running this project.

---

## AWS Account Requirements

| Requirement | Description |
|-------------|-------------|
| **AWS Account** | Active AWS account with appropriate permissions |
| **Region** | Project defaults to `us-east-1`; Bedrock model must be available in your region |
| **Permissions** | Ability to create IAM roles, Lambda, DynamoDB, SNS, EventBridge, Step Functions, SSM documents |

---

## AWS Services to Enable

### 1. Amazon Inspector 2

- **Enable** Inspector 2 in your account/region
- **Enable EC2 scanning** (agent-based or agentless)
- Inspector must be able to scan your RHEL 8 instances

**Note**: The project does not enable Inspector via Terraform. Enable it manually in the AWS Console or via the Inspector API.

### 2. Amazon Bedrock

- **Enable** Bedrock in your account
- **Request model access** for Claude (or the model in `bedrock_model_id`)
- Ensure the model/inference profile is available in your region

### 3. AWS Systems Manager

- **SSM Agent** must be installed and running on target EC2 instances
- Instances must be **managed nodes** (registered with SSM)
- Default RHEL 8 AMIs typically include the SSM agent

---

## EC2 Instance Requirements

| Requirement | Description |
|-------------|-------------|
| **OS** | RHEL 8 (or compatible, e.g., CentOS 8, Rocky Linux 8) |
| **SSM Agent** | Installed and running |
| **IAM Instance Profile** | Must include `AmazonSSMManagedInstanceCore` (or equivalent) for SSM |
| **Network** | Access to SSM endpoints (VPC endpoint or internet) |
| **Inspector** | Instances must be in scope for Inspector scanning |

---

## Configuration Values

| Variable | Purpose | Example |
|----------|---------|---------|
| `approver_email` | Email for approval notifications | `admin@example.com` |
| `bedrock_model_id` | Bedrock model ARN or ID | Claude inference profile ARN |
| `environment` | Environment suffix for resource names | `dev`, `prod` |
| `region` | AWS region | `us-east-1` |

---

## SNS Email Subscription

After deployment:

1. SNS sends a **confirmation email** to `approver_email`
2. The approver must **click the confirmation link** to activate the subscription
3. Until confirmed, approval emails will not be delivered

---

## Summary Checklist

- [ ] AWS account with required permissions
- [ ] Inspector 2 enabled and EC2 scanning configured
- [ ] Bedrock enabled with Claude (or chosen model) access
- [ ] RHEL 8 EC2 instances with SSM agent and IAM role
- [ ] Approver email address configured
- [ ] SNS subscription confirmed (after first deploy)
