# Lambda Usage in AIOps Linux Patching

This document explains how AWS Lambda is used in this project, with diagrams.

---

## Role: Central Orchestrator

The Lambda function (`ai-patch-{env}-lambda`) is the **central orchestrator** of the workflow. It has **three invocation paths** that perform different roles:

| Invoker | Purpose |
|---------|---------|
| **EventBridge** (Inspector) | Process new CVE findings: AI decision, DynamoDB, Step Functions, SNS |
| **EventBridge** (EC2 stopped) | Circuit-breaker: detect patched instance failure, record in cve_patch_failures |
| **Step Functions** | Execute SSM patching after human approval (with pre-patch circuit-breaker check) |

---

## Invocation Paths Diagram

```mermaid
flowchart TB
    subgraph Path1["Path 1: CVE Processing"]
        EB[EventBridge<br/>Inspector event]
        EB --> L1[Lambda invoked]
        L1 --> EXTRACT[Extract CVE, severity, instance_id]
        EXTRACT --> BEDROCK[Call Bedrock]
        BEDROCK --> DYNAMO[Store in DynamoDB]
        DYNAMO --> SF_START[Start Step Functions]
        DYNAMO --> SNS_EMAIL[Send SNS email]
    end

    subgraph Path2["Path 2: SSM Execution"]
        SF[Step Functions<br/>approved=true]
        SF --> L2[Lambda invoked<br/>action=run_ssm]
        L2 --> CHECK[Pre-patch check<br/>cve_patch_failures]
        CHECK -->|blocked| SNS_BLOCK[SNS alert]
        CHECK -->|ok| SSM[Start SSM Automation]
        SSM --> RECORD[Record patch_execution]
    end

    subgraph Path3["Path 3: Circuit-Breaker"]
        EB2[EventBridge<br/>EC2 stopped]
        EB2 --> L3[Lambda: handle_ec2_state_change]
        L3 --> CORRELATE[Check patch_executions]
        CORRELATE --> FAIL_STORE[Write cve_patch_failures]
    end

    EB -.->|event.detail| L1
    SF -.->|Payload: cve, instance_id, patch_mode| L2
    EB2 -.->|instance-id, state| L3
```

---

## Path 1: CVE Processing (EventBridge → Lambda)

**Trigger**: EventBridge when Inspector 2 emits a CVE finding.

**Flow**:

```mermaid
sequenceDiagram
    participant EB as EventBridge
    participant Lambda
    participant Bedrock
    participant DynamoDB
    participant SF as Step Functions
    participant SNS

    EB->>Lambda: Inspector event
    Lambda->>Lambda: Extract CVE, severity, instance_id
    Lambda->>Bedrock: Invoke model (patch decision)
    Bedrock-->>Lambda: patch_mode, risk_level, auto_execute
    Lambda->>DynamoDB: PutItem (store decision)
    Lambda->>SF: start_execution
    Lambda->>SNS: publish (approval email)
    Lambda-->>EB: Return decision
```

**Steps**:

1. **Extract** – Parse `detail.title`, `detail.severity`, `detail.resources[0].id` from the Inspector event
2. **Bedrock** – Call Claude for patch_mode, risk_level, auto_execute
3. **Fallback** – On error, use default `{ patch_mode: "security", risk_level: "medium", auto_execute: false }`
4. **DynamoDB** – Store decision for audit
5. **Step Functions** – Start approval workflow with `approved: false`
6. **SNS** – Send approval email to approver

---

## Path 2: SSM Execution (Step Functions → Lambda)

**Trigger**: Step Functions when the patch is approved (`$.approved == true`).

**Flow**:

```mermaid
sequenceDiagram
    participant SF as Step Functions
    participant Lambda
    participant SSM as SSM Automation

    SF->>Lambda: Invoke (action=run_ssm)
    Note over Lambda: Payload: cve, instance_id, patch_mode
    Lambda->>SSM: start_automation_execution
    SSM-->>Lambda: Execution started
    Lambda-->>SF: { status, cve }
```

**Steps**:

1. **Route** – Handler checks `event.action == "run_ssm"` and calls `run_ssm()`
2. **Pre-patch check** – Query `cve_patch_failures` for this CVE. If recent failure exists, skip SSM and send SNS alert; return `{ status: "Blocked", cve }`
3. **SSM** – Call `ssm.start_automation_execution` with InstanceId and PatchMode
4. **Record** – Write to `patch_executions` for failure correlation
5. **Return** – `{ status: "SSM Execution started", cve, execution_id }`

---

## Path 3: Circuit-Breaker (EventBridge EC2 → Lambda)

**Trigger**: EventBridge when an EC2 instance transitions to `stopped`.

**Flow**:

1. **Correlate** – Query `patch_executions` for this instance within last 45 minutes
2. **Record** – If a recent patch exists, write CVE to `cve_patch_failures` with instance metadata
3. **Return** – `{ status: "Failure recorded", instance_id, cves }`

---

## Handler Logic

```python
def lambda_handler(event, context):
    # Path 2: Step Functions (approval granted)
    if event.get("action") == "run_ssm":
        return run_ssm(event)

    # Path 3: Circuit-breaker (EC2 instance stopped)
    if event.get("source") == "aws.ec2" and event.get("detail-type") == "EC2 Instance State-change Notification":
        return handle_ec2_state_change(event)

    # Path 1: EventBridge (new CVE from Inspector)
    # ... Bedrock, DynamoDB, Step Functions, SNS ...
```

The handler routes by `event.action`, `event.source`, and `event.detail-type`.

---

## Environment Variables

| Variable | Purpose |
|----------|---------|
| `TABLE_NAME` | DynamoDB table for decisions |
| `MODEL_ID` | Bedrock model (e.g., Claude) |
| `SSM_DOCUMENT_NAME` | SSM Automation document name |
| `SNS_TOPIC_ARN` | SNS topic for approval emails |
| `STATE_MACHINE_ARN` | Step Functions state machine |
| `ENABLE_AUTO_EXECUTE` | Reserved for future use |
| `PATCH_FAILURES_TABLE` | DynamoDB table for CVE patch failures (circuit-breaker) |
| `PATCH_EXECUTIONS_TABLE` | DynamoDB table for patch execution tracking (circuit-breaker) |
| `CVE_BLOCK_TTL_DAYS` | Days to block a CVE after failure (default: 7) |
| `PATCH_CORRELATION_MINUTES` | Window to correlate instance stop with patch (default: 45) |

---

## IAM Permissions

The Lambda execution role needs:

| Service | Permission | Use |
|---------|------------|-----|
| **Bedrock** | `bedrock:InvokeModel` | AI patch decision |
| **SSM** | `ssm:StartAutomationExecution` | Start patching |
| **DynamoDB** | `dynamodb:PutItem`, `GetItem`, `Query`, `DeleteItem` | Decisions, circuit-breaker tables |
| **SNS** | `sns:Publish` | Approval email, CVE blocked alert |
| **Step Functions** | `states:StartExecution` | Start approval workflow |
| **EC2** | `ec2:DescribeInstances` | Get instance metadata for failure records |
| **CloudWatch Logs** | `logs:*` | Logging |

---

## Configuration

| Attribute | Value |
|-----------|-------|
| **Function name** | `ai-patch-{env}-lambda` |
| **Runtime** | Python 3.12 |
| **Handler** | `handler.lambda_handler` |
| **Timeout** | 30 seconds |

---

## Summary Diagram

```mermaid
flowchart LR
    subgraph Triggers["Invokers"]
        EB[EventBridge Inspector]
        EB2[EventBridge EC2]
        SF[Step Functions]
    end

    subgraph Lambda["Lambda Function"]
        ROUTE{"Route"}
        PATH1[Path 1: CVE Processing]
        PATH2[Path 2: run_ssm]
        PATH3[Path 3: Circuit-breaker]
    end

    subgraph Path1Actions["Path 1 Actions"]
        B[Bedrock]
        D[DynamoDB]
        S[Step Functions]
        N[SNS]
    end

    subgraph Path2Actions["Path 2 Actions"]
        CHECK[Pre-patch check]
        SSM[SSM Automation]
    end

    EB --> ROUTE
    EB2 --> ROUTE
    SF --> ROUTE
    ROUTE -->|Inspector| PATH1
    ROUTE -->|run_ssm| PATH2
    ROUTE -->|EC2 stopped| PATH3
    PATH1 --> B
    PATH1 --> D
    PATH1 --> S
    PATH1 --> N
    PATH2 --> CHECK
    CHECK --> SSM
    PATH3 --> D
```

---

## Key Takeaways

1. **Single function, two paths** – One Lambda handles both CVE processing and SSM execution.
2. **Path selection** – `event.action == "run_ssm"` selects the SSM path.
3. **Orchestration** – Lambda coordinates Bedrock, DynamoDB, Step Functions, SNS, and SSM.
4. **EventBridge** – Invokes Lambda for each Inspector CVE finding.
5. **Step Functions** – Invokes Lambda after approval to start SSM patching.
