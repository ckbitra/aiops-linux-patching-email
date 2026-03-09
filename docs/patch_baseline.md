# Patch Baseline

This document explains what a patch baseline is and how it is used in this project.

---

## What Is a Patch Baseline?

A **patch baseline** is an SSM Patch Manager configuration that defines:

- **Which patches** are approved for installation
- **Which patches** are explicitly rejected
- **Severity levels** to include or exclude
- **Compliance rules** for reporting

Patch baselines help ensure consistent, controlled patching across instances.

---

## How It's Used in This Project

When the AI recommends **`patch_mode: baseline`**, the SSM document runs `AWS-RunPatchBaseline`:

```json
{
  "name": "baselinePatch",
  "action": "aws:runCommand",
  "inputs": {
    "DocumentName": "AWS-RunPatchBaseline",
    "InstanceIds": ["{{ InstanceId }}"],
    "Parameters": {
      "Operation": ["Install"],
      "RebootOption": ["RebootIfNeeded"]
    }
  }
}
```

`AWS-RunPatchBaseline` uses the **default patch baseline** for the account (or the baseline associated with the instance) unless overridden.

---

## Default Patch Baseline

| Baseline | Description |
|----------|-------------|
| **AWS-DefaultPatchBaseline** | AWS-managed; includes security updates for approved packages |
| **AWS-AmazonLinuxDefaultPatchBaseline** | For Amazon Linux |
| **Custom baselines** | You can create your own in Patch Manager |

For RHEL 8, the default baseline typically approves security-related updates. You can create a custom baseline for stricter control.

---

## Baseline vs Security vs Full

| Mode | Mechanism | Baseline used? |
|------|------------|----------------|
| **baseline** | `AWS-RunPatchBaseline` | Yes |
| **security** | `dnf upgrade --security` | No |
| **full** | `dnf upgrade` | No |

Only **baseline** mode uses a patch baseline. Security and full modes run DNF directly.

---

## Creating a Custom Baseline

1. Go to **Systems Manager → Patch Manager → Patch baselines**
2. Create a new baseline for **Amazon Linux 2 / RHEL**
3. Define approval rules (e.g., approve Critical and High after 7 days)
4. Associate the baseline with instances or a patch group

---

## Key Takeaways

- Patch baselines define **approved** patches for baseline mode
- This project uses the **default** baseline unless you configure otherwise
- For stricter control, create a **custom baseline** and associate it with your instances
