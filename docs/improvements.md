# AIOps Linux Patching – Improvement Ideas

This document captures potential enhancements to the AIOps Linux Patching workflow.

---

## 1. Circuit-Breaker: Halt Patching When CVE Causes Reboot Failure ✅ IMPLEMENTED

### Problem

If a CVE patch is applied and the node fails to reboot successfully, the project would continue patching other similar nodes with the same CVE. This can cause cascading failures—multiple nodes going offline instead of just one.

### Solution (Implemented)

The circuit-breaker is now implemented with the following components:

| Component | Implementation |
|-----------|----------------|
| **Failure detection** | EventBridge rule `ai-patch-{env}-ec2-stopped-rule` listens for EC2 instance state `stopped` |
| **Failure store** | DynamoDB table `ai-patch-{env}-cve-patch-failures` (PK: cve_id, SK: failed_at) |
| **Patch tracking** | DynamoDB table `ai-patch-{env}-patch-executions` (PK: instance_id, SK: started_at) for correlation |
| **Pre-patch check** | Before `run_ssm`, Lambda queries the failure store for recent failures (within `CVE_BLOCK_TTL_DAYS`, default 7) |
| **Conditional execution** | If a failure is found, skip SSM patching and send SNS alert: "CVE X blocked—previous patch caused reboot failure" |

### How It Works

1. **Patch execution tracking** – When SSM patching starts, Lambda records `instance_id`, `cve_id`, `patch_mode`, `ssm_execution_id`, `started_at` in `patch_executions`.
2. **Failure detection** – When an EC2 instance transitions to `stopped`, EventBridge invokes Lambda. Lambda checks if that instance was patched recently (within `PATCH_CORRELATION_MINUTES`, default 45). If yes, it records the CVE in `cve_patch_failures`.
3. **Pre-patch check** – Before starting SSM for a new patch, Lambda queries `cve_patch_failures` for that CVE. If a failure exists within the last 7 days, patching is skipped and an SNS alert is sent.
4. **Clearing the block** – Delete the failure record from `cve_patch_failures` for the CVE, or wait 7 days for the check to no longer match.

### Configuration

| Environment Variable | Default | Purpose |
|---------------------|---------|---------|
| `PATCH_FAILURES_TABLE` | (from Terraform) | DynamoDB table for CVE failures |
| `PATCH_EXECUTIONS_TABLE` | (from Terraform) | DynamoDB table for patch tracking |
| `CVE_BLOCK_TTL_DAYS` | 7 | Days to block a CVE after a failure |
| `PATCH_CORRELATION_MINUTES` | 45 | Window to correlate instance stop with recent patch |

---

## 2. Automated Recovery from AMI When Patch Causes Boot Failure

### Problem

When a patched node fails to reboot, recovery is manual. An engineer must find the AMI and restore the node.

### Current Behavior

- SSM creates an AMI backup before patching (`AI-Patch-{InstanceId}-{executionId}`)
- No service automatically restores from the AMI
- No detection of boot failure
- Engineer must manually find the AMI and launch a replacement or replace the root volume

### Proposed Solution

Add automated recovery when a patched instance fails to come back online:

| Component | Purpose |
|-----------|---------|
| **Failure detection** | EventBridge on EC2 state/status; CloudWatch alarm on instance health |
| **AMI lookup** | Lambda finds the most recent `AI-Patch-{InstanceId}-*` AMI from the SSM execution that patched this instance |
| **Recovery action** | Launch new instance from AMI, or replace root volume; update load balancer / DNS / ASG as needed |

### Considerations

- Recovery logic depends on how instances are used (standalone, ASG, load balancer, etc.)
- May need to preserve instance metadata (tags, IAM role, security groups) when launching replacement
- AMI retention must be long enough to allow recovery

---

## 3. AMI Retention and Cleanup

### Current Behavior

- AMIs are created with `AI-Patch-{InstanceId}-{executionId}` naming
- Cost docs assume ~7-day retention; cleanup is not automated in the project

### Proposed Solution

- Add lifecycle policy or Lambda to deregister AMIs and delete snapshots after N days
- Optionally retain AMIs longer for instances that failed to boot (until recovery is confirmed)

---

## Summary

| Improvement | Priority | Effort | Status |
|-------------|----------|--------|--------|
| Circuit-breaker (halt patching on CVE failure) | High | Medium | ✅ Implemented |
| Automated recovery from AMI | Medium | High | Pending |
| AMI retention and cleanup | Low | Low | Pending |
