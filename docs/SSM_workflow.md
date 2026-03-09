# AWS Systems Manager Usage for Patching

This document explains how AWS Systems Manager (SSM) is used for patching in this project, with workflow diagrams.

---

## Overview

SSM is responsible for **executing patches** on EC2 instances. It receives the instance ID and patch mode from the approval workflow, then:

1. Creates an AMI backup
2. Runs the appropriate patch command based on mode

---

## SSM Components Used

| Component | Purpose |
|-----------|---------|
| **SSM Automation** | Orchestrates the multi-step patching workflow (backup → patch) |
| **SSM Run Command** | Executes commands on target instances |
| **Patch Manager** | Used for `baseline` mode via `AWS-RunPatchBaseline` |
| **Custom SSM Document** | `AI-Patch-Automation-{env}` – defines the automation steps |

---

## Workflow: SSM in the Overall Project

```
Inspector (CVE) → EventBridge → Lambda → Bedrock → DynamoDB
                                        ↓
                              Step Functions (approval)
                                        ↓
                              Human approves (approved=true)
                                        ↓
                              Lambda (run_ssm) ──────────────────┐
                                        ↓                        │
                              ssm.start_automation_execution     │
                                        ↓                        │
┌───────────────────────────────────────────────────────────────┘
│
▼
┌─────────────────────────────────────────────────────────────┐
│              SSM AUTOMATION DOCUMENT                         │
│  AI-Patch-Automation-{env}                                   │
│                                                              │
│  1. createImage (AMI backup)                                 │
│  2. branchPatchMode (route by PatchMode)                     │
│  3. baselinePatch | securityUpdate | fullUpdate             │
└─────────────────────────────────────────────────────────────┘
                                        ↓
                              EC2 Instance (RHEL 8) patched
```

---

## SSM Automation Document Workflow

```mermaid
flowchart TB
    subgraph Input["Input Parameters"]
        INST["InstanceId"]
        MODE["PatchMode: baseline | security | full"]
    end

    subgraph Automation["SSM Automation Document"]
        CREATE["createImage<br/>aws:createImage<br/>AMI backup (NoReboot)"]
        BRANCH{"branchPatchMode<br/>aws:branch"}
        BASELINE["baselinePatch<br/>AWS-RunPatchBaseline"]
        SECURITY["securityUpdate<br/>AWS-RunShellScript"]
        FULL["fullUpdate<br/>AWS-RunShellScript"]
    end

    subgraph Commands["Commands Executed on Instance"]
        C1["Patch Manager: Install approved patches<br/>RebootIfNeeded"]
        C2["dnf upgrade --security -y<br/>needs-restarting -r → reboot"]
        C3["dnf clean all<br/>dnf upgrade -y<br/>needs-restarting -r → reboot"]
    end

    INST --> CREATE
    MODE --> BRANCH
    CREATE --> BRANCH
    BRANCH -->|baseline| BASELINE
    BRANCH -->|security| SECURITY
    BRANCH -->|full| FULL
    BASELINE --> C1
    SECURITY --> C2
    FULL --> C3
```

---

## Step-by-Step Explanation

### Step 1: createImage

| Attribute | Value |
|-----------|-------|
| **Action** | `aws:createImage` |
| **Purpose** | Create AMI backup before patching |
| **Inputs** | `InstanceId` from parameters |
| **Behavior** | Creates an AMI named `AI-Patch-{InstanceId}-{executionId}` with `NoReboot: true` |
| **Next** | Proceeds to `branchPatchMode` |

Creates a point-in-time backup so the instance can be restored if patching fails.

---

### Step 2: branchPatchMode

| Attribute | Value |
|-----------|-------|
| **Action** | `aws:branch` |
| **Purpose** | Route to the correct patch step based on `PatchMode` |
| **Choices** | baseline → baselinePatch, security → securityUpdate, full → fullUpdate |

Determines which patching strategy to run.

---

### Step 3a: baselinePatch

| Attribute | Value |
|-----------|-------|
| **Action** | `aws:runCommand` |
| **Document** | `AWS-RunPatchBaseline` (AWS managed) |
| **Parameters** | `Operation: Install`, `RebootOption: RebootIfNeeded` |
| **Use case** | Patch Manager baseline compliance; approved patches only |

Uses the configured patch baseline to install only approved patches. Most conservative option.

---

### Step 3b: securityUpdate

| Attribute | Value |
|-----------|-------|
| **Action** | `aws:runCommand` |
| **Document** | `AWS-RunShellScript` |
| **Commands** | `dnf upgrade --security -y` + conditional reboot |
| **Use case** | Security-related updates only |

Runs DNF to install only security updates. Reboots if required by `needs-restarting -r`.

---

### Step 3c: fullUpdate

| Attribute | Value |
|-----------|-------|
| **Action** | `aws:runCommand` |
| **Document** | `AWS-RunShellScript` |
| **Commands** | `dnf clean all`, `dnf upgrade -y` + conditional reboot |
| **Use case** | All package updates |

Cleans the DNF cache and installs all available updates. Reboots if needed.

---

## How SSM Is Invoked

The Lambda function `run_ssm` is called by Step Functions after human approval:

```python
ssm.start_automation_execution(
    DocumentName=SSM_DOCUMENT_NAME,  # AI-Patch-Automation-{env}
    Parameters={
        "InstanceId": [instance_id],
        "PatchMode": [patch_mode]    # baseline | security | full
    }
)
```

---

## Prerequisites for SSM Patching

| Requirement | Description |
|-------------|-------------|
| **SSM Agent** | Installed and running on the EC2 instance (default on Amazon Linux, RHEL AMIs) |
| **IAM Instance Profile** | Instance must have `AmazonSSMManagedInstanceCore` (or equivalent) |
| **Network** | Instance must reach SSM endpoints (VPC endpoint or internet) |
| **Patch Baseline** | For `baseline` mode, a patch baseline must be configured (e.g., `AWS-DefaultPatchBaseline`) |

---

## Summary Diagram

```mermaid
sequenceDiagram
    participant SF as Step Functions
    participant Lambda
    participant SSM as SSM Automation
    participant EC2 as EC2 Instance

    SF->>Lambda: Invoke (action=run_ssm)
    Lambda->>SSM: start_automation_execution(InstanceId, PatchMode)
    SSM->>EC2: createImage (AMI backup)
    SSM->>SSM: branchPatchMode
    alt baseline
        SSM->>EC2: AWS-RunPatchBaseline
    else security
        SSM->>EC2: dnf upgrade --security -y
    else full
        SSM->>EC2: dnf upgrade -y
    end
    EC2-->>SSM: Patch complete
    SSM-->>Lambda: Execution finished
```

---

## Key Takeaways

1. **SSM Automation** orchestrates backup and patching in a single document.
2. **Run Command** runs the actual patch commands on the instance.
3. **Patch Manager** (`AWS-RunPatchBaseline`) is used only for `baseline` mode.
4. **Security** and **full** modes use shell scripts with DNF.
5. An **AMI backup** is created before any patching.
