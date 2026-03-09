# Step Functions Usage in AIOps Linux Patching

This document explains how AWS Step Functions is used in this project for the approval workflow.

---

## Role: Human Approval Gate

Step Functions implements the **approval workflow** between the AI decision and patch execution. It:

1. Waits for human approval (up to 1 hour)
2. Checks whether the patch was approved
3. Invokes SSM (via Lambda) if approved, or fails if not

---

## Flow in the Overall Project

```
Lambda (AI decision) ──► sf.start_execution() ──► Step Functions starts
        │
        │  Input: { request_id, cve, instance_id, patch_mode, approved: false }
        │
        ▼
┌─────────────────────────────────────────────────────────────────┐
│                    STEP FUNCTIONS                                │
│  WaitForApproval (1 hr) → CheckApproval → RunSSMAutomation       │
│                                    └──► AbortPatch (if not approved)
└─────────────────────────────────────────────────────────────────┘
        │
        │  If approved: invokes Lambda with action=run_ssm
        ▼
Lambda (run_ssm) ──► SSM Automation ──► EC2 patched
```

---

## State Machine Diagram

```mermaid
stateDiagram-v2
    [*] --> WaitForApproval
    WaitForApproval: Wait 3600 seconds (1 hour)
    WaitForApproval --> CheckApproval: After wait
    CheckApproval: Choice: $.approved == true?
    CheckApproval --> RunSSMAutomation: approved = true
    CheckApproval --> AbortPatch: approved = false (default)
    RunSSMAutomation: Task: Invoke Lambda (run_ssm)
    RunSSMAutomation --> [*]: Succeeded
    AbortPatch: Fail: PatchNotApproved
```

---

## Flowchart Diagram

```mermaid
flowchart LR
    subgraph Input["Execution Input"]
        REQ["request_id"]
        CVE["cve"]
        INST["instance_id"]
        MODE["patch_mode"]
        APPROVED["approved: false"]
    end

    subgraph SF["Step Functions"]
        WAIT["WaitForApproval<br/>Wait 3600s"]
        CHECK{"CheckApproval<br/>$.approved?"}
        RUN["RunSSMAutomation<br/>Lambda invoke"]
        ABORT["AbortPatch<br/>Fail"]
    end

    subgraph Result["Outcome"]
        SSM["Lambda → SSM → Patch"]
        FAIL["PatchNotApproved"]
    end

    Input --> WAIT
    WAIT --> CHECK
    CHECK -->|true| RUN
    CHECK -->|false| ABORT
    RUN --> SSM
    ABORT --> FAIL
```

---

## State-by-State Explanation

### 1. WaitForApproval

| Attribute | Value |
|-----------|-------|
| **Type** | Wait |
| **Duration** | 3,600 seconds (1 hour) |
| **Purpose** | Gives the approver time to review the email and approve |
| **Next** | CheckApproval |

The execution pauses for 1 hour. During this time, the approver receives the SNS email and can approve or reject.

---

### 2. CheckApproval

| Attribute | Value |
|-----------|-------|
| **Type** | Choice |
| **Condition** | `$.approved` equals `true` |
| **If true** | Next: RunSSMAutomation |
| **Default** | Next: AbortPatch |

Evaluates the `approved` field in the execution input. If `true`, the workflow continues to patching; otherwise it fails.

---

### 3. RunSSMAutomation

| Attribute | Value |
|-----------|-------|
| **Type** | Task |
| **Resource** | `arn:aws:states:::lambda:invoke` |
| **Action** | Invokes the Lambda with `action: "run_ssm"` |
| **Payload** | `cve`, `instance_id`, `patch_mode` from execution input |
| **On success** | Execution ends (End: true) |

Invokes the Lambda function, which starts the SSM Automation document to patch the instance.

---

### 4. AbortPatch

| Attribute | Value |
|-----------|-------|
| **Type** | Fail |
| **Error** | PatchNotApproved |
| **Cause** | User did not approve patch |

Terminates the execution when the patch is not approved (or the wait times out without approval).

---

## How Step Functions Is Started

The Lambda function starts an execution after the AI decision and SNS notification:

```python
approval_payload = {
    "request_id": request_id,
    "cve": cve,
    "instance_id": instance_id,
    "patch_mode": decision.get("patch_mode"),
    "approved": False
}

sf.start_execution(
    stateMachineArn=STATE_MACHINE_ARN,
    name=f"approval-{request_id}",
    input=json.dumps(approval_payload)
)
```

Each CVE finding gets its own execution, named `approval-{request_id}`.

---

## Execution Input and Output

### Input (from Lambda)

```json
{
  "request_id": "uuid",
  "cve": "CVE-2024-1234",
  "instance_id": "i-0123456789abcdef0",
  "patch_mode": "security",
  "approved": false
}
```

### Approval Mechanism

The `approved` field must be set to `true` for patching to run. This typically requires:

- An approval interface (API, console, or custom app) that starts a new execution with `approved: true` and the same payload, or
- A callback/task-token pattern where the approver triggers a `SendTaskSuccess` with the updated input

The current design uses a Wait + Choice on `$.approved`; the approval flow must ensure the execution input has `approved: true` when the Choice state runs.

---

## ASL Definition Reference

```json
{
  "Comment": "AI Patch Approval Workflow",
  "StartAt": "WaitForApproval",
  "States": {
    "WaitForApproval": {
      "Type": "Wait",
      "Seconds": 3600,
      "Next": "CheckApproval"
    },
    "CheckApproval": {
      "Type": "Choice",
      "Choices": [
        {
          "Variable": "$.approved",
          "BooleanEquals": true,
          "Next": "RunSSMAutomation"
        }
      ],
      "Default": "AbortPatch"
    },
    "RunSSMAutomation": {
      "Type": "Task",
      "Resource": "arn:aws:states:::lambda:invoke",
      "Parameters": {
        "FunctionName": "...",
        "Payload": {
          "action": "run_ssm",
          "cve": "$.cve",
          "instance_id": "$.instance_id",
          "patch_mode": "$.patch_mode"
        }
      },
      "End": true
    },
    "AbortPatch": {
      "Type": "Fail",
      "Error": "PatchNotApproved",
      "Cause": "User did not approve patch"
    }
  }
}
```

---

## Summary

| Aspect | Detail |
|--------|--------|
| **Purpose** | Human approval gate between AI decision and SSM patching |
| **Trigger** | Lambda calls `start_execution` after each CVE finding |
| **Wait time** | 1 hour |
| **Success path** | approved=true → Lambda (run_ssm) → SSM |
| **Failure path** | approved=false → AbortPatch (Fail) |
| **State machine** | `ai-patch-{env}-approval-sm` |
