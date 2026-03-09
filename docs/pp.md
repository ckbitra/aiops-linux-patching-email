---
marp: true
theme: default
paginate: true
---

<!--
How to present:
- Marp: Install "Marp for VS Code" extension, open this file, use "Marp: Toggle" to preview
- Export: Marp CLI can export to PDF/HTML: marp presentation.md --pdf
- Alternative: Use --- as slide breaks with reveal.js, Slidev, or similar
-->

# AIOps Linux Patching
## AI-Driven Vulnerability Remediation for RHEL 8

---

# Agenda

1. The Problem
2. Solution Overview
3. Architecture
4. Workflow
5. AI Decision Engine
6. Human Approval
7. Cost & Value
8. Summary & Next Steps

---

# The Problem

- **Volume**: 1,000+ EC2 instances, hundreds of CVE findings per month
- **Manual triage**: Slow, inconsistent, doesn't scale
- **Risk**: Wrong patch mode can cause downtime or leave gaps
- **Compliance**: Need audit trail of decisions

**Goal**: Automate triage, keep humans in the loop, maintain audit trail

---

# Solution Overview

| Component | Role |
|-----------|------|
| **Inspector** | Find CVEs on EC2 |
| **Bedrock (Claude)** | Recommend patch mode per CVE |
| **Step Functions** | Human approval gate |
| **SSM** | Execute patches safely |

**Event-driven** → Inspector finds CVE → AI suggests → Human approves → SSM patches

---

# Architecture

```
Inspector → EventBridge → Lambda → Bedrock
                ↓              ↓
           DynamoDB      Step Functions
                ↓              ↓
              SNS         (approval)
                           ↓
                    Lambda → SSM → EC2
```

---

# Workflow: 6 Stages

1. **Trigger** – Inspector finds CVE
2. **Event** – EventBridge invokes Lambda
3. **AI Decision** – Bedrock recommends baseline/security/full
4. **Approval** – Step Functions waits 1 hour; human approves
5. **Notification** – SNS email to approver
6. **Patching** – SSM creates AMI backup, then patches

---

# Patch Modes

| Mode | What it does |
|------|--------------|
| **baseline** | Patch Manager approved patches only |
| **security** | `dnf upgrade --security` |
| **full** | `dnf upgrade` (all packages) |

AI chooses based on CVE + severity. Human can override before approval.

---

# AI Decision Engine (Bedrock)

**Input**: CVE ID, Severity (from Inspector)

**Output**: patch_mode, risk_level, auto_execute

**How**: Claude uses training knowledge + severity. No live CVE lookup.

**Fallback**: If Bedrock fails → default to `security` mode

---

# Human Approval

- Step Functions waits **1 hour**
- Approver receives **SNS email** with CVE, severity, suggested patch mode
- If approved → Lambda runs SSM
- If not approved or timeout → Workflow fails (PatchNotApproved)

**Safety**: No automatic patching without human approval

---

# Cost (1,000 hosts)

| Service | Monthly |
|---------|---------|
| Inspector | $1,258 |
| EBS (AMI backup) | $490 |
| SSM | $8 |
| Bedrock | $8 |
| **Total** | **~$1,765** |

**~$1.76 per host per month**

---

# Why AI?

**Pros**: Context-aware, scales, low cost (~$8/mo), audit trail, human-in-the-loop

**Cons**: Non-deterministic, no real-time exploitability, hallucination risk

**Recommendation**: Use AI for triage; keep approval required. Good fit for this project.

---

# Key Takeaways

1. **Event-driven** – Inspector triggers the flow
2. **AI-assisted** – Bedrock recommends; humans approve
3. **Safe** – AMI backup before patching
4. **Auditable** – DynamoDB stores every decision
5. **Production-ready** – SSM + Bedrock with approval

---

# Tech Stack

| Layer | AWS Service |
|-------|-------------|
| Detection | Inspector 2 |
| Events | EventBridge |
| Compute | Lambda |
| AI | Bedrock (Claude) |
| Data | DynamoDB |
| Approval | Step Functions |
| Notification | SNS |
| Patching | SSM Automation |

---

# Deployment

- **Terraform** – Infrastructure as Code
- **Prerequisites** – Inspector enabled, Bedrock access, SSM on instances
- **Post-deploy** – Confirm SNS subscription

```bash
terraform init && terraform plan && terraform apply
```

---

# Documentation

- `docs/1.workflow.md` – Full workflow
- `docs/architecture.md` – System design
- `docs/bedrock.md` – AI value & alternatives
- `docs/total_cost.md` – Cost breakdown
- `docs/` – 20+ docs covering all components

---

# Questions?

**Project**: AIOps Linux Patching  
**Target**: RHEL 8 EC2 instances  
**Stack**: Inspector, EventBridge, Lambda, Bedrock, Step Functions, SNS, SSM
