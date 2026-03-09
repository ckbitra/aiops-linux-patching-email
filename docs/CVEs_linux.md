# CVEs on EC2 RHEL 8 Instances

This document explains Common Vulnerabilities and Exposures (CVEs) in the context of Amazon EC2 instances running Red Hat Enterprise Linux 8 (RHEL 8) and how this project addresses them.

---

## What Are CVEs?

**CVE** (Common Vulnerabilities and Exposures) is a standardized identifier for known security vulnerabilities in software. Each CVE has a unique ID (e.g., `CVE-2024-1234`) and describes a specific vulnerability that could be exploited.

- **Format**: `CVE-YYYY-NNNNN` (year + sequential number)
- **Source**: Maintained by MITRE and the CVE Program
- **Scope**: Operating systems, applications, libraries, firmware

---

## How CVEs Affect EC2 RHEL 8 Instances

RHEL 8 EC2 instances run Linux with packages managed by **DNF** (Dandified YUM). CVEs can affect:

| Component | Examples |
|-----------|----------|
| **Kernel** | Linux kernel vulnerabilities |
| **System packages** | glibc, openssl, systemd |
| **User-space packages** | nginx, postgresql, python3 |
| **Libraries** | Shared libraries used by applications |

When a CVE is disclosed, Red Hat and other vendors publish security advisories (e.g., RHSA) and patches. Unpatched instances remain exposed until updates are applied.

---

## How CVEs Are Discovered on RHEL 8

### 1. AWS Inspector 2

- **Agent-based**: SSM agent on the instance reports installed packages; Inspector compares against known CVE databases
- **Agentless**: Inspector can scan without an agent (requires different setup)
- **Output**: Inspector emits events with CVE ID, severity, and affected instance

### 2. Package Manager

- **`dnf updateinfo list security`** – Lists available security updates
- **`dnf updateinfo info`** – Shows CVE details for packages
- **`needs-restarting -r`** – Checks if a reboot is required after patching

### 3. Red Hat Insights

- Red Hat’s SaaS for analyzing RHEL systems
- Can identify CVEs and compliance issues

---

## RHEL 8 Patching in This Project

This project uses three patch modes for RHEL 8:

| Mode | Command / Document | Use Case |
|------|-------------------|----------|
| **baseline** | `AWS-RunPatchBaseline` | Patch Manager baseline compliance; approved patches only |
| **security** | `dnf upgrade --security -y` | Security-related updates only |
| **full** | `dnf upgrade -y` | All package updates |

### Security Updates Only

```bash
dnf upgrade --security -y
if ! needs-restarting -r; then reboot; fi
```

### Full Updates

```bash
dnf clean all
dnf upgrade -y
if ! needs-restarting -r; then reboot; fi
```

### Reboot Handling

After patching, kernel or critical system updates may require a reboot. The `needs-restarting -r` command checks if a reboot is needed; the script reboots only when necessary.

---

## Severity Levels

CVEs are often assigned severity (e.g., by CVSS):

| Severity | Typical CVSS | Action |
|----------|--------------|--------|
| **CRITICAL** | 9.0–10.0 | Patch immediately |
| **HIGH** | 7.0–8.9 | Patch soon |
| **MEDIUM** | 4.0–6.9 | Patch in planned window |
| **LOW** | 0.1–3.9 | Patch when convenient |

Inspector provides severity in the event; the AI uses it to recommend patch mode and risk level.

---

## Workflow in This Project

1. **Inspector** finds a CVE on an RHEL 8 EC2 instance
2. **EventBridge** routes the event to Lambda
3. **Bedrock** suggests patch mode (baseline/security/full) based on CVE and severity
4. **Human** approves the patch
5. **SSM** runs the chosen patch mode (AMI backup first, then DNF or Patch Manager)

---

## Best Practices for RHEL 8 CVE Management

1. **Enable Inspector** for continuous scanning
2. **Patch security updates** regularly; prioritize CRITICAL and HIGH
3. **Use a patch baseline** for controlled, approved updates
