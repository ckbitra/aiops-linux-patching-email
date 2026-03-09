# DynamoDB Usage in AIOps Linux Patching

This document explains at what stage DynamoDB is used in this project and how it fits into the workflow.

---

## Stage: After AI Decision, Before Approval Notification

DynamoDB is used **only in the initial CVE-processing path** of the Lambda, and **only for writes**. It is not used when the Lambda is invoked by Step Functions with `action: "run_ssm"`.

---

## Flow Position

```
Inspector → EventBridge → Lambda
                            │
                            ├─ 1. Extract CVE, severity, instance_id
                            ├─ 2. Call Bedrock (AI decision)
                            ├─ 3. ★ DynamoDB: Store decision ★
                            ├─ 4. Start Step Functions execution
                            └─ 5. Publish SNS email
```

DynamoDB is used **immediately after** the AI decision and **before** starting Step Functions and sending the SNS email.

---

## What Gets Stored

From `handler.py` (lines 99–111):

```python
table.put_item(
    Item={
        "cve_id": cve,                    # CVE identifier (hash key)
        "timestamp": datetime.utcnow().isoformat(),
        "decision": decision,              # {patch_mode, risk_level, auto_execute}
        "severity": severity,
        "instance_id": instance_id,
        "request_id": request_id
    }
)
```

Each item is one CVE finding plus its AI decision.

---

## Details

### 1. Usage by Table

- **decisions** – Lambda writes with `put_item`; never reads. Used for audit.
- **cve_patch_failures** – Lambda writes (on EC2 stopped) and reads (before run_ssm). Circuit-breaker failure store.
- **patch_executions** – Lambda writes (when SSM starts) and reads (on EC2 stopped). Circuit-breaker correlation.

### 2. Purpose: Audit and History

- Records every AI decision for each CVE.
- Supports compliance, incident review, and tuning of the AI.
- Enables later analysis (e.g., how often each patch mode was chosen).

### 3. When It Runs

- Only when the Lambda is triggered by **Inspector via EventBridge**.
- Not when the Lambda is invoked by **Step Functions** with `action: "run_ssm"` (that path skips DynamoDB).

### 4. Table Design

| Table | Hash Key | Range Key | Purpose |
|-------|----------|-----------|---------|
| `ai-patch-{env}-decisions` | `cve_id` | — | AI decisions (audit trail) |
| `ai-patch-{env}-cve-patch-failures` | `cve_id` | `failed_at` | Circuit-breaker: CVE failures |
| `ai-patch-{env}-patch-executions` | `instance_id` | `started_at` | Circuit-breaker: patch tracking |

All tables use on-demand billing (pay per request).

### 5. Failure Handling

- DynamoDB write errors are caught and logged; the workflow continues.
- SNS and Step Functions still run even if the DynamoDB write fails.

---

## Circuit-Breaker Tables

### cve_patch_failures

Stores CVE patch failures when an instance stops after being patched (potential reboot failure).

| Attribute | Type | Description |
|-----------|------|--------------|
| `cve_id` | S (PK) | CVE identifier |
| `failed_at` | S (SK) | ISO timestamp of failure |
| `instance_id` | S | Instance that failed |
| `instance_type` | S | EC2 instance type |
| `ami_id` | S | AMI ID at time of patch |
| `failure_reason` | S | e.g., `instance_stopped_after_patch` |

### patch_executions

Tracks patch executions for failure correlation. When an EC2 instance stops, Lambda checks if it was recently patched.

| Attribute | Type | Description |
|-----------|------|-------------|
| `instance_id` | S (PK) | Instance ID |
| `started_at` | S (SK) | ISO timestamp when patch started |
| `cve_id` | S | CVE being patched |
| `patch_mode` | S | baseline / security / full |
| `ssm_execution_id` | S | SSM Automation execution ID |

---

## Summary

| Aspect | Detail |
|--------|--------|
| **Stage** | After Bedrock, before SNS and Step Functions |
| **Operation** | Write only (`PutItem`) |
| **Purpose** | Audit trail and historical record of AI decisions |
| **Used by workflow?** | No – downstream steps do not read from DynamoDB |
