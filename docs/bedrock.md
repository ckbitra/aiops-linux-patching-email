# Amazon Bedrock in AIOps Linux Patching

This document explains how Amazon Bedrock adds value to this project, what happens without it, and how the workflow compares when using AWS SSM alone.

---

## How Bedrock Adds Value

### Role: AI-Powered Patch Decision Engine

Bedrock (via Claude) acts as a **decision engine** that recommends how to patch each CVE based on context, rather than fixed rules.

| Input | Output |
|-------|--------|
| CVE identifier | `patch_mode`: baseline, security, or full |
| Severity (LOW, MEDIUM, HIGH, CRITICAL) | `risk_level`: low, medium, high, critical |
| | `auto_execute`: true or false (for future use) |

### Value Delivered

1. **Context-aware decisions**  
   The model can infer that a critical kernel CVE may warrant `full` updates, while a low-severity library CVE might only need `security` updates. Rule-based logic would need many explicit rules to approximate this.

2. **Adaptability**  
   New CVEs and severity patterns can be handled without changing code. The model uses general security knowledge rather than hard-coded mappings.

3. **Informed approval**  
   The email includes AI-suggested patch mode and risk level, so approvers can make faster, better-informed decisions.

4. **Low cost**  
   At ~$8/month for 2,000 decisions, the marginal cost is small compared to Inspector and other services.

5. **Consistent triage**  
   AI triages every finding in a uniform way, reducing human fatigue and inconsistency.

---

## What Happens Without Bedrock

### Fallback Behavior

When Bedrock fails (timeout, error, or invalid response), the Lambda uses a **fixed default**:

```python
decision = {
    "patch_mode": "security",
    "risk_level": "medium",
    "auto_execute": False
}
```

### Implications

| Aspect | With Bedrock | Without Bedrock (fallback) |
|--------|--------------|----------------------------|
| **Patch mode** | AI chooses baseline/security/full | Always `security` |
| **Risk level** | AI infers from CVE | Always `medium` |
| **Workflow** | Continues | Continues |
| **Approval** | Human still approves | Human still approves |
| **SSM execution** | Uses AI recommendation | Uses `security` mode |

The workflow still runs: SNS, Step Functions, and SSM all execute. The only change is that every CVE gets the same `security` recommendation instead of a tailored one.

### If Bedrock Were Removed Entirely

You could replace it with **rule-based logic** in the Lambda:

```python
# Example: severity → patch_mode mapping
if severity == "CRITICAL":
    patch_mode = "full"
elif severity == "HIGH":
    patch_mode = "security"
else:
    patch_mode = "baseline"
```

**Trade-off**: Simpler and deterministic, but less flexible. You must maintain rules for new CVE patterns and edge cases.

---

## Using AWS SSM Alone (No Bedrock, No Custom Lambda)

### What SSM Patch Manager Provides

**AWS Systems Manager Patch Manager** can patch instances without any AI or custom Lambda:

| Feature | Description |
|---------|-------------|
| **Patch baselines** | Define which patches are approved (e.g., `AWS-DefaultPatchBaseline`) |
| **Maintenance windows** | Schedule when patching runs |
| **Run Command** | `AWS-RunPatchBaseline` installs approved patches on target instances |

### SSM-Only Workflow

```
Patch Manager Maintenance Window (scheduled)
         │
         ▼
    AWS-RunPatchBaseline
         │
         ▼
    Patches installed on instances (no per-CVE decision)
```

- **No Inspector integration** – Patching is time-based, not CVE-triggered
- **No per-CVE decision** – Same baseline for all instances
- **No approval workflow** – Patches run automatically in the maintenance window

### Comparison: This Project vs SSM Alone

| Aspect | This Project (with Bedrock) | SSM Patch Manager Alone |
|--------|----------------------------|--------------------------|
| **Trigger** | Inspector CVE finding | Maintenance window (schedule) |
| **Decision** | AI recommends patch mode per CVE | Baseline defines approved patches |
| **Approval** | Human approves each patch run | No per-run approval (or manual) |
| **Patch mode** | baseline / security / full per CVE | Single baseline for all |
| **AMI backup** | Before each patch run | Not included (add separately) |

### When SSM Alone Is Enough

- Patching on a fixed schedule (e.g., weekly)
- Same baseline for all instances
- No need for per-CVE or per-finding decisions
- No need for Inspector-driven, event-based patching

### When Bedrock Adds Value

- Event-driven patching when Inspector finds a CVE
- Different patch modes (baseline/security/full) per finding
- Human approval with AI-suggested patch mode and risk level
- Context-aware triage without maintaining many rules

---

## Summary

| Scenario | Decision Source | Trigger | Approval |
|----------|-----------------|---------|----------|
| **This project (with Bedrock)** | AI (Claude) | Inspector CVE | Human |
| **This project (Bedrock fails)** | Default `security` | Inspector CVE | Human |
| **Rule-based (no Bedrock)** | Lambda rules | Inspector CVE | Human |
| **SSM alone** | Patch baseline | Maintenance window | None (scheduled) |

Bedrock adds value by providing **context-aware, per-CVE patch recommendations** that would otherwise require extensive rule logic or manual review. SSM handles the actual patching; Bedrock improves the decision of *how* to patch each finding.

---

## Understanding SSM for Patching

**Yes, it is important** to understand how AWS Systems Manager works with patching. SSM is what actually patches your instances.

| Aspect | Why it matters |
|--------|----------------|
| **Patch execution** | SSM Run Command and Patch Manager run the patch commands on EC2. Without SSM, nothing gets patched. |
| **Patch baselines** | They define which patches are approved. Misconfiguration can block needed fixes or allow risky ones. |
| **Instance registration** | Instances must be managed by SSM (SSM agent, IAM role, network access). Unregistered instances are not patchable. |
| **Automation document** | Your project uses SSM Automation (`createImage`, `aws:runCommand`). You need to understand how it runs and what it does. |
| **Troubleshooting** | Failed patches, timeouts, and reboot behavior are diagnosed via SSM execution history and logs. |

Understanding SSM is required to run and operate this patching workflow in production.

---

## SSM vs Bedrock in Production

**Both can be used in production**, but they do different jobs:

| Service | Role | Production use |
|---------|------|----------------|
| **SSM** | Executes patching on instances | **Yes** – standard AWS service for production patching |
| **Bedrock** | Suggests patch mode (baseline/security/full) | **Yes** – with human approval, as in this project |

### SSM in Production

- Designed for production workloads
- Widely used for EC2 patching
- Deterministic and auditable
- Required for this workflow to apply patches

### Bedrock in Production

- Can be used in production with appropriate controls
- This project already has:
  - Human approval before patching
  - Audit trail in DynamoDB
  - Fallback to a default decision if Bedrock fails
- If you prefer not to use AI in production, you can replace Bedrock with rule-based logic and keep SSM unchanged

### Production Options Summary

| Choice | Result |
|--------|--------|
| **SSM only** | Patching works (e.g., via maintenance windows and baselines), but no per-CVE AI recommendations |
| **SSM + Bedrock** | AI recommendations plus human approval; suitable for production with the current design |
| **SSM + rules (no Bedrock)** | Deterministic, production-ready, but without AI-driven patch mode selection |
