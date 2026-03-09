# SNS and SES in AIOps Linux Patching

This document explains Amazon SNS and Amazon SES, which one is used in this project, and how it fits into the workflow.

---

## What Are SNS and SES?

### Amazon SNS (Simple Notification Service)

**SNS** is a pub/sub messaging service that delivers messages to multiple endpoints.

| Aspect | Description |
|--------|-------------|
| **Purpose** | Publish messages to topics; subscribers receive them |
| **Protocols** | Email, SMS, HTTPS, SQS, Lambda, and more |
| **Model** | Topic → Subscriptions → Delivery |
| **Use cases** | Alerts, fan-out, event notifications, push notifications |

**How it works**: You create a topic, add subscriptions (e.g., email address), and publish messages. SNS delivers to all subscribers.

---

### Amazon SES (Simple Email Service)

**SES** is an email sending and receiving service for transactional and marketing email.

| Aspect | Description |
|--------|-------------|
| **Purpose** | Send and receive email programmatically |
| **Focus** | Email only (no SMS, no SQS, etc.) |
| **Features** | Custom domains, bounce/complaint handling, templates |
| **Use cases** | Transactional email, newsletters, alerts |

**How it works**: You call the SES API to send email. You control sender, recipient, subject, and body.

---

## SNS vs SES for Email

| Aspect | SNS | SES |
|--------|-----|-----|
| **Email delivery** | Via topic + email subscription | Direct API send |
| **Setup** | Topic + subscription; publish to topic | Configure domain/identity; call SendEmail |
| **Fan-out** | One publish → many subscribers | One send per recipient (or batch) |
| **Templates** | No | Yes |
| **Best for** | One-to-many notifications | Transactional, marketing email |

---

## Usage in This Project

### SNS: **Yes, used**

This project uses **SNS** to send approval emails to the approver.

### SES: **No, not used**

**SES** is not used. There is no SES configuration, client, or API calls in the project.

---

## How SNS Is Used

### Configuration (Terraform)

| Resource | Purpose |
|----------|---------|
| **SNS Topic** | `ai-patch-{env}-approval-topic` |
| **Subscription** | Email subscription to `var.approver_email` |
| **Protocol** | `email` |

When a message is published to the topic, SNS sends an email to the subscribed address.

### Invocation (Lambda)

After the AI decision and Step Functions start, the Lambda publishes to the SNS topic:

```python
sns.publish(
    TopicArn=SNS_TOPIC_ARN,
    Subject=f"Approval Required: Patch {cve}",
    Message=sns_message
)
```

### Message Content

- **Subject**: `Approval Required: Patch {CVE}`
- **Body**: CVE, severity, instance ID, suggested patch mode, risk level, request ID

---

## SNS Workflow Diagram

```mermaid
flowchart LR
    subgraph CVE["CVE Processing"]
        LAMBDA[Lambda]
    end

    subgraph SNS["SNS"]
        TOPIC[SNS Topic<br/>approval-topic]
        SUB[Email Subscription<br/>approver@example.com]
    end

    subgraph Delivery["Delivery"]
        EMAIL[Email to Approver]
    end

    LAMBDA -->|sns.publish| TOPIC
    TOPIC --> SUB
    SUB --> EMAIL
```

---

## SNS in the Overall Workflow

```mermaid
sequenceDiagram
    participant Inspector
    participant EB as EventBridge
    participant Lambda
    participant Bedrock
    participant DynamoDB
    participant SF as Step Functions
    participant SNS
    participant Approver

    Inspector->>EB: CVE finding
    EB->>Lambda: Invoke
    Lambda->>Bedrock: AI decision
    Bedrock-->>Lambda: patch_mode, risk_level
    Lambda->>DynamoDB: Store decision
    Lambda->>SF: start_execution
    Lambda->>SNS: publish (approval email)
    SNS->>Approver: Email delivered
    Note over Approver: Approver reviews and approves
```

---

## Flow Position

```
Lambda (after Bedrock, DynamoDB, Step Functions start)
        │
        ├──► Step Functions (start_execution)
        │
        └──► SNS (publish) ──► Email to approver
```

SNS is used **in parallel** with starting the Step Functions execution. Both happen in the same Lambda invocation.

---

## When SES Might Be Used Instead

You could use **SES** instead of SNS for approval emails if you need:

| Requirement | SNS | SES |
|-------------|-----|-----|
| Simple one-approver email | ✓ | ✓ |
| Custom "From" domain | Limited | ✓ |
| HTML templates | No | ✓ |
| Bounce/complaint handling | Basic | Advanced |
| Multiple recipients per message | Via multiple subscriptions | Via API |

For a single approver and plain-text content, SNS is sufficient. SES is useful when you need more control over email (domain, templates, deliverability).

---

## Summary

| Service | Used? | Purpose |
|---------|-------|---------|
| **SNS** | Yes | Send approval email to approver via topic + email subscription |
| **SES** | No | Not used in this project |

SNS delivers the approval notification so the approver can review the CVE and decide whether to approve the patch.
