# Rule Logic: What Bedrock Decides

This document explains the decision logic that Bedrock (Claude) performs when it receives a CVE finding. The AI has no explicit rules—it uses its training—but this describes the **equivalent rule logic** a human or rules engine would apply to produce similar decisions.

---

## Inputs and Outputs

### Inputs (from Inspector)

| Input | Source | Example |
|-------|--------|---------|
| **CVE** | `detail.title` | `CVE-2024-1234` |
| **Severity** | `detail.severity` | `LOW`, `MEDIUM`, `HIGH`, `CRITICAL` |

### Outputs (AI decision)

| Output | Values | Purpose |
|--------|--------|---------|
| **patch_mode** | `baseline`, `security`, `full` | Which patching strategy to use |
| **risk_level** | `low`, `medium`, `high`, `critical` | How urgent the finding is |
| **auto_execute** | `true`, `false` | Whether to skip human approval (currently unused in workflow) |

---

## Equivalent Rule Logic

### 1. Severity → Risk Level

The risk level typically mirrors the Inspector severity:

| Inspector Severity | Typical risk_level |
|--------------------|--------------------|
| CRITICAL | critical |
| HIGH | high |
| MEDIUM | medium |
| LOW | low |

The AI may adjust based on CVE context (e.g., a well-known critical CVE might stay `critical` even if severity is misreported).

---

### 2. Severity + CVE → Patch Mode

The patch mode determines how aggressively to patch:

| patch_mode | What it does | Use case |
|------------|--------------|----------|
| **baseline** | Patch Manager baseline only; approved patches | Conservative, compliance-focused |
| **security** | `dnf upgrade --security`; security updates only | Most common for CVE response |
| **full** | `dnf upgrade`; all package updates | Critical issues, broad remediation |

**Equivalent rules:**

| Severity | Typical patch_mode | Rationale |
|----------|--------------------|-----------|
| **CRITICAL** | `full` or `security` | Critical CVEs need immediate remediation; full may be chosen for kernel or system-wide issues |
| **HIGH** | `security` | Security updates address the vulnerability without unnecessary changes |
| **MEDIUM** | `security` or `baseline` | Security for known CVEs; baseline for lower risk |
| **LOW** | `baseline` | Minimal change; approved patches only |

---

### 3. Auto-Execute Logic

`auto_execute` suggests whether human approval can be skipped. In this project it is **not used**—all patches require approval.

**Equivalent rules (if used):**

| Condition | auto_execute | Rationale |
|-----------|--------------|------------|
| CRITICAL or HIGH severity | `false` | Always require human approval for high-risk patches |
| MEDIUM severity | `false` | Default to approval for safety |
| LOW severity + non-production | `true` (hypothetical) | Could auto-patch in dev/test |
| Any production | `false` | Never auto-patch production without approval |

---

## CVE-Specific Logic (AI Advantage)

The AI can use **CVE identifier** knowledge that rules cannot easily encode:

| CVE pattern | AI behavior | Rule equivalent |
|-------------|-------------|-----------------|
| Known critical (e.g., Log4j, Shellshock) | May choose `full` even if severity is MEDIUM | Would need hard-coded CVE list |
| Kernel CVEs | May prefer `full` for complete fix | Would need CVE-to-package mapping |
| Library-only CVEs | May choose `security` | Would need vulnerability DB lookup |
| Unknown/new CVE | Falls back to severity-based logic | Same as rule-based |

---

## Pseudocode: Rule-Based Equivalent

```python
def decide_patch(cve: str, severity: str) -> dict:
    # Risk level: mirror severity
    severity_to_risk = {
        "CRITICAL": "critical",
        "HIGH": "high",
        "MEDIUM": "medium",
        "LOW": "low"
    }
    risk_level = severity_to_risk.get(severity, "medium")

    # Patch mode: severity-based
    if severity == "CRITICAL":
        patch_mode = "full"  # or "security" for conservative
    elif severity == "HIGH":
        patch_mode = "security"
    elif severity == "MEDIUM":
        patch_mode = "security"
    else:  # LOW
        patch_mode = "baseline"

    # Auto-execute: always false for safety
    auto_execute = False

    return {
        "patch_mode": patch_mode,
        "risk_level": risk_level,
        "auto_execute": auto_execute
    }
```

---

## How the AI Differs from Rules

| Aspect | Rule-based | AI (Bedrock) |
|--------|------------|--------------|
| **Severity mapping** | Fixed table | Can adjust for CVE context |
| **CVE knowledge** | Requires CVE list or DB | Uses training on known CVEs |
| **Edge cases** | Must be coded | Handled by general reasoning |
| **Consistency** | Deterministic | May vary slightly between runs |
| **Maintenance** | Update rules for new patterns | No code change; prompt tuning only |

---

## Summary

Bedrock effectively performs:

1. **Severity → risk_level** – Map Inspector severity to an internal risk level
2. **Severity + CVE → patch_mode** – Choose baseline, security, or full based on severity and CVE context
3. **auto_execute** – Set to `false` in practice (approval always required)

The AI adds value by using CVE-specific knowledge and context that would otherwise require large rule sets or external vulnerability databases.
