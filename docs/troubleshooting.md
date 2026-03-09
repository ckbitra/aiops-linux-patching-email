# Troubleshooting

This document covers common issues and how to debug them.

---

## Issue: No Approval Emails Received

**Possible causes**:

| Cause | Solution |
|-------|----------|
| SNS subscription not confirmed | Check inbox; click confirmation link |
| Wrong email in `approver_email` | Update variable and re-apply |
| SNS in different region | Ensure SNS topic is in same region as Lambda |
| Inspector not finding CVEs | No CVEs = no workflow = no emails |

**Check**: SNS Topic → Subscriptions → Status should be "Confirmed".

---

## Issue: Lambda Fails on Bedrock

**Possible causes**:

| Cause | Solution |
|-------|----------|
| Bedrock not enabled | Enable Bedrock in console |
| Model access not granted | Request access for Claude in Bedrock |
| Wrong `MODEL_ID` | Verify model ARN in Lambda env vars |
| Region mismatch | Model must be available in Lambda's region |

**Check**: CloudWatch Logs for Lambda; look for "Bedrock or parsing error".

---

## Issue: Step Functions Not Invoking Lambda

**Possible causes**:

| Cause | Solution |
|-------|----------|
| Step Functions role missing `lambda:InvokeFunction` | Add IAM policy to `sf_role` |
| `STATE_MACHINE_ARN` not set in Lambda | Add to Lambda env vars |
| `approved` never set to true | Implement approval mechanism |

**Check**: Step Functions execution history; check for failed state transitions.

---

## Issue: SSM Patching Fails

**Possible causes**:

| Cause | Solution |
|-------|----------|
| Instance not managed by SSM | Verify instance in SSM Fleet Manager |
| Missing IAM instance profile | Add `AmazonSSMManagedInstanceCore` |
| Network: no SSM endpoint access | VPC endpoint or internet for SSM |
| Wrong instance ID | Verify payload from Step Functions |

**Check**: SSM → Run Command / Automation → Execution history.

---

## Issue: No Events from Inspector

**Possible causes**:

| Cause | Solution |
|-------|----------|
| Inspector not enabled | Enable Inspector 2 |
| EC2 scanning not enabled | Enable in Inspector settings |
| Instance not in scope | Check Inspector coverage |
| EventBridge rule disabled | Enable the rule |

**Check**: EventBridge → Rules → Rule enabled; Inspector → Findings.

---

## Issue: CVE Patching Blocked (Circuit-Breaker)

**Symptom**: SNS email says "CVE Patching Blocked"; SSM never runs for a CVE.

**Cause**: A previous patch for this CVE caused an instance to stop (reboot failure). The circuit-breaker blocks further patching for 7 days.

**Solutions**:

| Action | How |
|--------|-----|
| Clear the block | Delete the item from `cve_patch_failures` DynamoDB table for this CVE |
| Wait for expiry | After 7 days (`CVE_BLOCK_TTL_DAYS`), the check no longer matches |
| False positive | If the instance was stopped intentionally (not a patch failure), clear the block manually |

**Check**: DynamoDB → `ai-patch-{env}-cve-patch-failures` → Query by `cve_id`.

---

## Issue: Circuit-Breaker Not Recording Failures

**Possible causes**:

| Cause | Solution |
|-------|----------|
| EC2 stopped rule disabled | Enable `ai-patch-{env}-ec2-stopped-rule` in EventBridge |
| Instance stopped > 45 min after patch | Increase `PATCH_CORRELATION_MINUTES` |
| Lambda missing DynamoDB permissions | Verify IAM policy includes `cve_patch_failures` and `patch_executions` |
| Lambda missing EC2 permissions | Verify `ec2:DescribeInstances` for failure metadata |

**Check**: CloudWatch Logs for "Recorded CVE patch failure" or "No recent patch for this instance".

---

## Debugging: CloudWatch Logs

| Component | Log group |
|-----------|-----------|
| Lambda | `/aws/lambda/ai-patch-{env}-lambda` |
| Step Functions | Execution history in console |

**Useful log lines**:

- `Received event:` – Raw Lambda input
- `Raw model output:` – Bedrock response
- `Bedrock or parsing error:` – AI fallback triggered
- `Executing SSM Automation for` – SSM path invoked
- `Recorded CVE patch failure:` – Circuit-breaker recorded a failure
- `Recorded patch execution:` – Patch tracking for correlation
- `CVE blocked alert sent` – Patching skipped due to circuit-breaker

---

## Debugging: Execution Flow

1. **Inspector** → Check Findings in Inspector console
2. **EventBridge** → Check rule invocations and targets
3. **Lambda** → Check invocations and logs
4. **Step Functions** → Check execution status and input/output
5. **SSM** → Check Automation execution history
