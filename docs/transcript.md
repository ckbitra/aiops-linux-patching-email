# AIOps Linux Patching — Full Transcript

This document combines the narration from all video scripts in the `videos/` directory. Read this instead of watching the videos.

---

## 1. Workflow

This video walks through the AIOps Linux Patching workflow. The system automates vulnerability remediation for RHEL 8 EC2 instances using AWS Inspector, AI decisions, human approval, and SSM.

**Step one is the trigger.** AWS Inspector 2 scans EC2 instances and emits an event when it finds a CVE. The event includes the CVE ID, severity, and instance ID.

**Step two is event processing.** EventBridge listens for Inspector events and invokes the Lambda function. The Lambda extracts CVE, severity, and instance ID from the event.

**Step three is the AI decision.** The Lambda calls Bedrock, which uses Claude to recommend a patch mode—baseline, security, or full—plus a risk level. The decision is stored in DynamoDB for audit.

**Step four is the approval workflow.** The Lambda starts a Step Functions execution and sends an SNS email to the approver. Step Functions waits up to one hour. If the approver sets approved to true, it invokes the Lambda again to run SSM. Otherwise, the workflow fails with PatchNotApproved.

**Step five is notification—the SNS email.** Step six is patching. When approved, the Lambda starts SSM Automation, which creates an AMI backup, then runs the chosen patch mode: baseline uses Patch Manager, security runs dnf upgrade --security, and full runs dnf upgrade for all packages.

That's the full flow: Inspector finds a CVE, EventBridge triggers Lambda, Bedrock recommends a patch mode, the approver gets an email, and after approval, SSM patches the instance.

---

## 2. Prerequisites

Before deploying the AIOps Linux Patching project, you need a few things in place.

You need an active AWS account with permissions to create Lambda, DynamoDB, SNS, EventBridge, Step Functions, and SSM resources. The project defaults to us-east-1, and your Bedrock model must be available in that region.

Enable Amazon Inspector 2 and EC2 scanning. The project does not enable Inspector via Terraform—you do that manually in the console or via the API.

Enable Bedrock and request access to Claude or the model you use. Ensure the model is available in your region.

For Systems Manager, your EC2 instances need the SSM agent installed and running, and they must be managed nodes. RHEL 8 AMIs usually include the agent. Each instance needs an IAM profile with AmazonSSMManagedInstanceCore and network access to SSM endpoints.

Set the approver email, Bedrock model ID, and environment name in Terraform variables.

After deployment, SNS sends a confirmation email to the approver. The approver must click the link to activate the subscription. Until that's done, approval emails won't be delivered.

Quick checklist: AWS account, Inspector enabled, Bedrock enabled, RHEL 8 instances with SSM, approver email configured, and SNS subscription confirmed.

---

## 3. Architecture

This video covers the system architecture of the AIOps Linux Patching project.

The architecture has several layers. Detection: Inspector 2 finds CVEs. Event: EventBridge routes events to Lambda. Orchestration: Lambda coordinates everything. AI: Bedrock recommends patch mode. Data: DynamoDB stores decisions. Approval: Step Functions enforces human approval. Notification: SNS emails the approver. Patching: SSM runs the actual patches on EC2.

The data flow is linear. Inspector finds a CVE, EventBridge invokes Lambda, Lambda calls Bedrock and stores the result in DynamoDB, starts Step Functions, and sends SNS. After approval, Step Functions invokes Lambda again, which starts SSM Automation to patch the instance.

All resources use the prefix ai-patch plus the environment name. For example, the Lambda is ai-patch-dev-lambda, the DynamoDB table is ai-patch-dev-decisions, and so on.

Security-wise, Lambda runs with an IAM role and no hardcoded secrets. DynamoDB stores decisions without PII. SNS delivers only to the configured approver. SSM requires instances to be managed nodes with the right IAM.

Everything runs in a single region. There's no cross-region replication. That's the architecture in a nutshell.

---

## 4. Deployment

This video shows how to deploy the AIOps Linux Patching project with Terraform.

You need Terraform 1.5 or later and AWS credentials configured. See the prerequisites doc if you haven't set those up.

Create a terraform.tfvars file or use environment variables. Set region, environment, approver email, and the Bedrock model ID. The model ID is typically an inference profile ARN from the Bedrock console.

Run terraform init to initialize, terraform plan to preview changes, and terraform apply to deploy. Type yes when prompted.

After deployment, confirm the SNS subscription. Check the approver's inbox and click the confirmation link. If the Lambda doesn't have STATE_MACHINE_ARN, add it in the console or in Terraform.

The Step Functions ASL file may use template variables like aws_region and account_id. If those aren't substituted, use Terraform's templatefile function to inject them when defining the state machine.

Enable Inspector 2 manually—Terraform doesn't do that. Then you're ready to receive CVE findings.

Use terraform output to see the Lambda name, SNS topic ARN, Step Functions ARN, and SSM document name. To tear everything down, run terraform destroy.

---

## 5. AWS Inspector

AWS Inspector 2 is the source of CVE findings. It continuously scans EC2 instances and emits events when it finds vulnerabilities. The project doesn't configure Inspector—it consumes those events.

Inspector must be enabled separately. When it finds a CVE, it publishes an event with source aws.inspector2. The Lambda expects detail.title for the CVE ID, detail.severity for LOW through CRITICAL, and detail.resources zero id for the instance ID.

The project creates an EventBridge rule that matches all Inspector events and invokes the Lambda. So every Inspector finding triggers the workflow.

Prerequisites: enable Inspector 2, enable EC2 scanning, and ensure your instances are in scope. Agent-based scanning uses the SSM agent; agentless is an alternative. The Terraform only sets up the EventBridge rule—Inspector itself is enabled manually.

---

## 6. EventBridge

EventBridge is the trigger for the workflow. It sits between Inspector and Lambda. When Inspector emits a CVE event, EventBridge matches it and invokes the Lambda.

The rule is named ai-patch plus environment, hyphen, inspector-rule. The event pattern is simple: source equals aws.inspector2. Any Inspector event matches. The target is the Lambda function.

EventBridge is only used for this Inspector-to-Lambda connection. Step Functions, SNS, SSM—none of those use EventBridge. And for AWS service events like Inspector, ingestion and same-account delivery are typically free.

The Lambda can also be invoked directly by Step Functions with action run_ssm. That path doesn't go through EventBridge. So EventBridge is purely the entry point when a new CVE is found.

---

## 7. Lambda

The Lambda function is the central orchestrator. It has two invocation paths. Path one: EventBridge invokes it when Inspector finds a CVE. Path two: Step Functions invokes it after approval to run SSM.

The handler checks event.action. If it's run_ssm, it calls run_ssm and starts SSM Automation. Otherwise, it processes the CVE: extract data, call Bedrock, store in DynamoDB, start Step Functions, and send SNS.

Path one uses Bedrock, DynamoDB, Step Functions, and SNS. Path two only uses SSM. Same function, different logic based on who invoked it.

Environment variables include TABLE_NAME, MODEL_ID, SSM_DOCUMENT_NAME, SNS_TOPIC_ARN, and STATE_MACHINE_ARN. The Lambda needs permissions for Bedrock, SSM, DynamoDB, SNS, and Step Functions.

Runtime is Python 3.12, timeout 30 seconds. One function handles both CVE processing and SSM execution.

---

## 8. DynamoDB

DynamoDB is used for one thing: storing the AI patch decision after Bedrock returns it. It's write-only. The Lambda never reads from it.

The flow is: Bedrock returns a decision, Lambda writes to DynamoDB, then starts Step Functions and sends SNS. DynamoDB sits between the AI decision and the approval notification.

Each item has cve_id as the hash key, plus timestamp, decision, severity, instance_id, and request_id. The purpose is audit—you can review what the AI recommended for each CVE.

If the DynamoDB write fails, the Lambda catches the error and continues. SNS and Step Functions still run. The workflow doesn't depend on DynamoDB for execution—it's for history and compliance.

---

## 9. Step Functions

Step Functions implements the human approval gate. After the AI decision, the Lambda starts a Step Functions execution and sends an email. Step Functions waits up to one hour for approval.

The state machine has four states. WaitForApproval waits 3600 seconds. CheckApproval checks if approved is true. If yes, it goes to RunSSMAutomation, which invokes the Lambda with action run_ssm. If no, it goes to AbortPatch and fails.

RunSSMAutomation passes cve, instance_id, and patch_mode to the Lambda. The Lambda then starts SSM Automation. So Step Functions is the gate between the AI decision and actual patching.

The Lambda starts the execution with approved false. The approver must set approved to true before the wait ends. That typically requires an approval interface—API, console, or custom app—that updates the execution or starts a new one with approved true.

The state machine is defined in the ASL JSON file. Each CVE gets its own execution named approval plus the request ID.

---

## 10. SSM Patching Workflow

SSM executes the actual patches. When Step Functions invokes the Lambda with run_ssm, the Lambda starts the SSM Automation document with the instance ID and patch mode.

The document has three main steps. First, createImage creates an AMI backup with NoReboot. Second, branchPatchMode routes based on patch mode. Third, one of three patch steps runs: baselinePatch, securityUpdate, or fullUpdate.

Baseline uses AWS-RunPatchBaseline—Patch Manager with Install and RebootIfNeeded. Security runs dnf upgrade --security and reboots if needed. Full runs dnf clean all and dnf upgrade for all packages.

SSM Automation orchestrates this. Run Command runs the commands on the instance. Patch Manager is used only for baseline mode. Instances need the SSM agent, IAM profile, and network access to SSM.

The document is AI-Patch-Automation plus environment. It's defined in ssm_document.json and deployed by Terraform.

---

## 11. SNS and SES

SNS is a pub/sub service that delivers messages to subscribers. SES is an email service for transactional and marketing email. This project uses SNS, not SES.

SNS is used to send the approval email. The Lambda publishes to an SNS topic that has an email subscription. When you publish, SNS delivers the message to the subscribed email address.

The topic is ai-patch plus environment, hyphen, approval-topic. The subscription uses the approver email from the Terraform variable. The message includes CVE, severity, instance ID, suggested patch mode, and risk level.

SES is not used. If you needed custom domains, HTML templates, or more control over deliverability, you could switch to SES. For a single approver and plain text, SNS is enough.

---

## 12. Amazon Bedrock

Bedrock adds value by acting as an AI patch decision engine. It receives CVE and severity and returns patch_mode, risk_level, and auto_execute. The model can infer that a critical kernel CVE might need full updates while a low-severity library CVE might only need security updates.

If Bedrock fails, the Lambda uses a default: patch_mode security, risk_level medium, auto_execute false. The workflow continues—SNS, Step Functions, SSM all run. You just lose the tailored recommendation.

Without Bedrock entirely, you could use rule-based logic in the Lambda—for example, if severity is CRITICAL use full, else if HIGH use security, else baseline. Simpler and deterministic, but less flexible.

SSM alone can patch without any AI. Patch Manager with maintenance windows runs on a schedule. No Inspector, no per-CVE decision, no approval workflow. This project adds AI and approval on top of SSM.

For production, both SSM and Bedrock can be used. SSM is required for patching. Bedrock is optional—you can replace it with rules. With human approval and an audit trail, Bedrock is suitable for production.

---

## 13. Rule Logic

The AI has no explicit rules—it uses its training. But we can describe the equivalent rule logic. Inputs are CVE and severity. Outputs are patch_mode, risk_level, and auto_execute.

Risk level typically mirrors severity: CRITICAL to critical, HIGH to high, and so on. Patch mode: CRITICAL often gets full or security, HIGH gets security, MEDIUM gets security or baseline, LOW gets baseline.

Auto_execute is false in practice—approval is always required. The AI can also use CVE-specific knowledge—for example, known critical CVEs like Log4j might get full even if severity is MEDIUM. Rules would need a hard-coded list.

The docs include pseudocode for a rule-based equivalent. The AI differs by handling edge cases and CVE context without maintaining large rule sets. The trade-off is determinism versus flexibility.

---

## 14. Patch Baseline

A patch baseline defines which patches are approved for installation in SSM Patch Manager. It controls what gets installed when you use baseline mode.

When the AI recommends baseline, the SSM document runs AWS-RunPatchBaseline with Install and RebootIfNeeded. That uses the default patch baseline for the account unless you've configured a custom one.

Only baseline mode uses a patch baseline. Security and full modes run DNF directly—dnf upgrade --security or dnf upgrade. No baseline involved.

You can create custom baselines in Patch Manager—for example, approve Critical and High after 7 days. Associate the baseline with instances or patch groups. The project uses the default unless you change that.

---

## 15. CVEs on RHEL 8

CVEs are standardized identifiers for known security vulnerabilities. Each has an ID like CVE-2024-1234. They affect operating systems, applications, and libraries.

On RHEL 8 EC2 instances, CVEs can affect the kernel, system packages, and user-space packages. Inspector discovers them by comparing installed packages against CVE databases. You can also use dnf updateinfo list security to see available security updates.

This project uses three patch modes. Baseline uses Patch Manager. Security runs dnf upgrade --security. Full runs dnf upgrade. After patching, needs-restarting -r checks if a reboot is required.

Severity maps to action: CRITICAL patch immediately, HIGH patch soon, MEDIUM and LOW in planned windows. Inspector provides severity; the AI uses it to recommend patch mode.

---

## 16. CVEs on Windows

CVEs work the same way on Windows—they're standardized vulnerability IDs. Windows EC2 instances can have CVEs in the OS, components like .NET, and applications. Microsoft publishes patches on Patch Tuesday and out-of-band for critical issues.

Inspector can scan Windows instances. Windows uses Windows Update or WSUS instead of DNF. Patch Manager supports Windows via AWS-RunPatchBaseline with Windows parameters.

This project does not support Windows—it's built for RHEL 8. To add Windows, you'd need to extend the SSM document with a Windows branch and define Windows patch modes. Inspector already supports Windows; the events would include Windows instance IDs.

---

## 17. Pros and Cons of AI

Using AI for patch decisions has pros and cons. Pros: consistent automated triage, context-aware decisions, scales with volume, low cost, human-in-the-loop, audit trail, and adaptability without code changes.

Cons: non-deterministic behavior, no real-time exploitability context, hallucination risk, added latency, dependency on Bedrock, limited explainability, prompt sensitivity, and possible over-reliance.

The recommendation is yes—use AI for this project. Human approval is required, so risk is limited. High volume makes AI useful. Cost is low. There's an audit trail and fallback if Bedrock fails. Be cautious for critical production and regulated environments. For low volume, rule-based might be enough.

---

## 18. IAM and Security

The Lambda role needs permissions for Bedrock, SSM, DynamoDB, SNS, and Step Functions. It uses bedrock:InvokeModel, ssm:StartAutomationExecution, dynamodb:PutItem on the decisions table, and sns:Publish on the approval topic. It also needs states:StartExecution for Step Functions—add that if it's missing.

The Step Functions role needs lambda:InvokeFunction to call the Lambda when approved. Add an inline or managed policy if that's not configured.

There are no hardcoded secrets. The Bedrock model ID and approver email are in env vars or Terraform. Lambda and Step Functions use IAM roles. For least privilege, consider scoping Bedrock and SSM to specific ARNs instead of star.

Audit: DynamoDB stores decisions, SSM has execution history, Lambda and Step Functions have CloudWatch logs. You can trace the full flow for compliance.

---

## 19. Troubleshooting

Common issues and how to debug them.

**No approval emails:** Check that the SNS subscription is confirmed. The approver must click the link in the confirmation email. Verify the approver email in Terraform.

**Lambda fails on Bedrock:** Enable Bedrock, request model access, verify MODEL_ID, and check the region. Look at CloudWatch Logs for "Bedrock or parsing error".

**Step Functions not invoking Lambda:** The Step Functions role needs lambda:InvokeFunction. Add STATE_MACHINE_ARN to Lambda env vars. And ensure approved gets set to true—you may need to implement the approval mechanism.

**SSM patching fails:** Verify the instance is a managed node in Fleet Manager, check the IAM instance profile has AmazonSSMManagedInstanceCore, and ensure network access to SSM. Check SSM execution history for details.

**No events from Inspector:** Enable Inspector 2, enable EC2 scanning, confirm instances are in scope, and ensure the EventBridge rule is enabled. Use CloudWatch Logs for Lambda and Step Functions execution history to trace the flow.

---

## 20. Total Cost

For 1,000 hosts with 2 findings per host per month and 70% approval rate, the estimated monthly cost is around 1,765 dollars. The biggest cost is Inspector at about 1,258 dollars—that's 71 percent. EBS snapshots for AMI backups are about 490 dollars. SSM Automation is about 8 dollars, Bedrock about 8 dollars. Lambda, SNS, DynamoDB, and Step Functions are negligible.

Assumptions: 2 CVE findings per host per month, 1,400 approved patches, 7-day AMI retention. Cost per host is about 1.76 dollars per month. To reduce cost, use agent-based Inspector instead of agentless, shorten AMI retention, or skip the createImage step if you don't need backups.

Sensitivity: fewer findings lowers cost; more findings increases it. Higher approval rate increases SSM and EBS costs. The cost doc has a full breakdown and references to AWS pricing pages.
