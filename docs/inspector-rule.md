# AWS Inspector Usage in AIOps Linux Patching

This document explains when and how AWS Inspector is used in this project.

---

## Role: Source of CVE Findings (Workflow Trigger)

**AWS Inspector 2** is the **source** of vulnerability findings that start the entire AIOps patching workflow. The project does not configure or deploy Inspector—it **consumes** events that Inspector emits when it finds CVEs on EC2 instances.

---

## Flow Position

```
AWS Inspector 2
    │
    │  Continuously scans EC2 instances for vulnerabilities
    │  Emits events when findings are detected
    │
    ▼
EventBridge (matches source: aws.inspector2)
    │
    ▼
Lambda → Bedrock → DynamoDB → Step Functions → SNS → SSM
```

Inspector is the **first step**—without Inspector findings, the workflow never starts.

---

## When Inspector Is Used

| Aspect | Detail |
|-------|--------|
| **When** | Whenever Inspector 2 detects a vulnerability (CVE) on an EC2 instance |
| **What** | Software vulnerability scans of EC2 instances (agent-based or agentless) |
| **Output** | Events published to the default event bus with `source: aws.inspector2` |

Inspector runs **continuously** in the background. This project reacts to its findings via EventBridge.

---

## What the Project Expects from Inspector

The Lambda expects Inspector events with this structure:

| Field | Path | Purpose |
|-------|------|---------|
| CVE identifier | `detail.title` | e.g., `CVE-2024-1234` |
| Severity | `detail.severity` | `LOW`, `MEDIUM`, `HIGH`, `CRITICAL` |
| Instance ID | `detail.resources[0].id` | EC2 instance ID (e.g., `i-0123456789abcdef0`) |

From `handler.py`:

```python
cve = event.get("detail", {}).get("title", "UNKNOWN")
severity = event.get("detail", {}).get("severity", "LOW")
instance_id = event.get("detail", {}).get("resources", [{}])[0].get("id", "i-xxxxxxxxxxxx")
```

---

## Project Configuration (EventBridge Rule)

The project creates an **EventBridge rule** that listens for Inspector events:

| Resource | Name | Purpose |
|----------|------|---------|
| Event rule | `ai-patch-{env}-inspector-rule` | Match Inspector 2 events |
| Event pattern | `source: ["aws.inspector2"]` | All Inspector findings |
| Target | Lambda function | Invoke AI Patch Handler |

**Note**: The project does **not** create or configure Inspector itself. Inspector must be enabled separately in your AWS account for EC2 scanning.

---

## Prerequisites

For this workflow to run, you must:

1. **Enable Amazon Inspector 2** in your account/region
2. **Enable EC2 scanning** (agent-based with SSM agent, or agentless)
3. **Ensure target instances** are registered with Systems Manager (for agent-based) or eligible for agentless scanning

The Terraform in this project only sets up the EventBridge rule and Lambda—it does not enable Inspector.

---

## Inspector Event Flow

1. Inspector scans EC2 instances (scheduled or continuous)
2. Inspector finds a CVE → emits an event to the default event bus
3. EventBridge rule matches `source: aws.inspector2`
4. EventBridge invokes the Lambda with the event payload
5. Lambda extracts CVE, severity, instance_id and starts the AI decision workflow

---

## Summary

| Aspect | Detail |
|-------|--------|
| **Role** | Source of CVE findings; triggers the workflow |
| **Configured by project?** | No—Inspector is enabled separately |
| **Project dependency** | EventBridge rule listens for `aws.inspector2` events |
| **Data used** | `detail.title`, `detail.severity`, `detail.resources[0].id` |
