# EventBridge Usage in AIOps Linux Patching

This document explains when and how EventBridge is used in this project.

---

## Stage: Workflow Trigger (Entry Point)

EventBridge is used at the **very beginning** of the workflow. It is the **trigger** that starts the entire AIOps patching process when AWS Inspector 2 detects a vulnerability.

---

## Flow Position

```
AWS Inspector 2 (CVE finding)
         │
         ▼
    EventBridge Rule  ← matches aws.inspector2 events
         │
         ▼
    Lambda (AI Patch Handler)
         │
         ├─ Bedrock → DynamoDB → Step Functions → SNS
         └─ (later) SSM Automation
```

EventBridge sits **between Inspector and Lambda**—it receives Inspector events and invokes the Lambda function.

---

## Configuration

From `main.tf`:

| Resource | Purpose |
|----------|---------|
| **Rule** | `ai-patch-{env}-inspector-rule` |
| **Event pattern** | `source: ["aws.inspector2"]` |
| **Target** | Lambda function (`ai-patch-{env}-lambda`) |
| **Permission** | Lambda allows invocation from `events.amazonaws.com` |

### Circuit-Breaker: EC2 Instance Stopped

| Resource | Purpose |
|----------|---------|
| **Rule** | `ai-patch-{env}-ec2-stopped-rule` |
| **Event pattern** | `source: ["aws.ec2"]`, `detail-type: EC2 Instance State-change Notification`, `detail.state: ["stopped"]` |
| **Target** | Lambda function (same as Inspector) |
| **Purpose** | Detect when a patched instance fails to come back (stopped); record CVE in failure store for circuit-breaker |

### Event Pattern

```json
{
  "source": ["aws.inspector2"]
}
```

Any event from AWS Inspector 2 matches this rule and triggers the Lambda.

---

## When It Runs

- **Trigger**: When Inspector 2 finds a vulnerability (CVE) on an EC2 instance
- **Event type**: AWS service event (management event)
- **Frequency**: Once per Inspector finding—depends on scan results and host count

---

## Event Payload (Inspector → Lambda)

The Lambda receives an event with this structure (simplified):

```json
{
  "source": "aws.inspector2",
  "detail": {
    "title": "CVE-2024-XXXX",
    "severity": "HIGH",
    "resources": [{ "id": "i-0123456789abcdef0" }]
  }
}
```

The Lambda extracts:
- `detail.title` → CVE identifier
- `detail.severity` → Severity level
- `detail.resources[0].id` → EC2 instance ID

### Event Payload (EC2 Stopped → Lambda)

```json
{
  "source": "aws.ec2",
  "detail-type": "EC2 Instance State-change Notification",
  "detail": {
    "instance-id": "i-0123456789abcdef0",
    "state": "stopped"
  }
}
```

The Lambda uses this to detect when a patched instance fails to come back online (circuit-breaker).

---

## Details

### 1. Two Rules, Same Target

- **Inspector rule** – Listens for `aws.inspector2` events (CVE findings)
- **EC2 stopped rule** – Listens for EC2 instance state `stopped` (circuit-breaker failure detection)
- Both rules target the same Lambda function; the handler routes by `event.source` and `event.detail-type`

### 2. No EventBridge in Later Stages

- Step Functions, SNS, SSM, and DynamoDB do **not** use EventBridge
- EventBridge is used only for the **Inspector → Lambda** connection

### 3. Cost

- AWS management/service events (e.g., Inspector) are typically free for ingestion and same-account delivery
- No additional EventBridge charges for this use case

### 4. Alternative Invocation Path

The Lambda can also be invoked **directly by Step Functions** with `action: "run_ssm"`. That path does **not** go through EventBridge—it is a direct Lambda invocation from the state machine.

---

## Summary

| Aspect | Detail |
|--------|--------|
| **Stage** | Entry point—trigger for the entire workflow |
| **Role** | Route Inspector 2 events to Lambda |
| **Event source** | `aws.inspector2` |
| **Target** | AI Patch Lambda function |
| **When** | Every time Inspector 2 emits a CVE finding |
