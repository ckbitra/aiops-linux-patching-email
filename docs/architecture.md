# System Architecture

This document provides a high-level architecture overview of the AIOps Linux Patching project.

---

## Architecture Diagram

```mermaid
flowchart TB
    subgraph External["External / AWS Services"]
        INSPECTOR[AWS Inspector 2]
        EC2[EC2 RHEL 8 Instances]
    end

    subgraph EventLayer["Event Layer"]
        EB[EventBridge]
    end

    subgraph Compute["Compute"]
        LAMBDA[Lambda]
    end

    subgraph AI["AI Layer"]
        BEDROCK[Bedrock Claude]
    end

    subgraph Data["Data Layer"]
        DYNAMO[(DynamoDB<br/>decisions, cve_patch_failures, patch_executions)]
    end

    subgraph Orchestration["Orchestration"]
        SF[Step Functions]
    end

    subgraph Notification["Notification"]
        SNS[SNS Topic]
    end

    subgraph Patching["Patching"]
        SSM[SSM Automation]
    end

    INSPECTOR -->|CVE finding| EB
    EC2 -->|instance stopped| EB
    EB --> LAMBDA
    LAMBDA --> BEDROCK
    LAMBDA --> DYNAMO
    LAMBDA --> SF
    LAMBDA --> SNS
    SF -->|approved| LAMBDA
    LAMBDA --> SSM
    SSM --> EC2
```

---

## Component Overview

| Layer | Components | Purpose |
|-------|------------|---------|
| **Detection** | Inspector 2 | Find CVEs on EC2 instances |
| **Event** | EventBridge | Route Inspector events to Lambda |
| **Orchestration** | Lambda | Central logic: AI, DynamoDB, Step Functions, SNS, SSM |
| **AI** | Bedrock | Patch mode recommendation |
| **Data** | DynamoDB | Audit trail of decisions |
| **Approval** | Step Functions | Human approval gate |
| **Notification** | SNS | Email approver |
| **Patching** | SSM | Execute patches on EC2 |

---

## Data Flow

```
1. Inspector finds CVE on EC2
2. EventBridge invokes Lambda
3. Lambda → Bedrock (AI decision)
4. Lambda → DynamoDB (store)
5. Lambda → Step Functions (start)
6. Lambda → SNS (email)
7. Human approves (within 1 hour)
8. Step Functions → Lambda (run_ssm)
9. Lambda → Pre-patch check (cve_patch_failures); if blocked → SNS alert, stop
10. Lambda → SSM Automation (record patch_execution)
11. SSM → EC2 (patch)

Circuit-breaker (parallel flow):
- EC2 instance stops → EventBridge → Lambda
- Lambda checks patch_executions (recent patch?)
- If yes → write cve_patch_failures
```

---

## Deployment Topology

All components are deployed in a **single AWS region** (configurable via `var.region`). There is no cross-region replication.

| Resource | Naming |
|----------|--------|
| Lambda | `ai-patch-{env}-lambda` |
| DynamoDB | `ai-patch-{env}-decisions`, `-cve-patch-failures`, `-patch-executions` |
| SNS Topic | `ai-patch-{env}-approval-topic` |
| Step Functions | `ai-patch-{env}-approval-sm` |
| SSM Document | `AI-Patch-Automation-{env}` |
| EventBridge Rules | `ai-patch-{env}-inspector-rule`, `-ec2-stopped-rule` |

---

## Security Boundaries

- **Lambda** runs in a VPC (or default) with an IAM role; no secrets in code
- **DynamoDB** stores decisions; no PII beyond instance IDs and CVE data
- **SNS** delivers to a single approver email; no public exposure
- **SSM** requires instances to be managed nodes with appropriate IAM
