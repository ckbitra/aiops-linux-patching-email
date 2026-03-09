# CVEs on EC2 Windows Instances

This document explains Common Vulnerabilities and Exposures (CVEs) in the context of Amazon EC2 instances running Microsoft Windows and how they differ from Linux patching.

---

## What Are CVEs?

**CVE** (Common Vulnerabilities and Exposures) is a standardized identifier for known security vulnerabilities in software. Each CVE has a unique ID (e.g., `CVE-2024-1234`) and describes a specific vulnerability that could be exploited.

- **Format**: `CVE-YYYY-NNNNN` (year + sequential number)
- **Source**: Maintained by MITRE and the CVE Program
- **Scope**: Operating systems, applications, libraries, firmware

---

## How CVEs Affect EC2 Windows Instances

Windows EC2 instances run Microsoft Windows (Server or Desktop). CVEs can affect:

| Component | Examples |
|-----------|----------|
| **Windows OS** | Kernel, SMB, RDP, Win32k |
| **Windows components** | .NET, PowerShell, IIS |
| **Microsoft applications** | SQL Server, Exchange (if installed) |
| **Third-party software** | Browsers, runtimes, drivers |

Microsoft publishes security updates (patches) on **Patch Tuesday** (second Tuesday of each month) and out-of-band for critical issues. Unpatched instances remain exposed until updates are applied.

---

## How CVEs Are Discovered on Windows

### 1. AWS Inspector 2

- **Agent-based**: Inspector agent on the instance reports installed software; Inspector compares against CVE databases
- **Agentless**: Inspector can scan Windows instances without an agent
- **Output**: Inspector emits events with CVE ID, severity, and affected instance

### 2. Windows Update

- **Windows Update** – Built-in service for Microsoft updates
- **WSUS** – Windows Server Update Services for centralized management
- **`Get-WindowsUpdate`** – PowerShell module to list available updates

### 3. Microsoft Defender / Security Center

- **Microsoft Defender for Endpoint** – Endpoint detection and vulnerability management
- **Azure Arc** – Can manage hybrid instances

---

## Windows Patching vs Linux

| Aspect | Linux (RHEL 8) | Windows |
|--------|----------------|---------|
| **Package manager** | DNF, yum | Windows Update, WSUS |
| **Patch source** | Red Hat repos, DNF | Microsoft Update, WSUS |
| **Patch cadence** | Continuous | Patch Tuesday + out-of-band |
| **Reboot** | Often required | Often required |
| **SSM document** | `AWS-RunPatchBaseline`, `AWS-RunShellScript` | `AWS-RunPatchBaseline` (Windows) |

---

## Windows Patching with AWS SSM

### Patch Manager

- **`AWS-RunPatchBaseline`** supports Windows instances
- Uses a patch baseline (e.g., `AWS-DefaultPatchBaseline`) for approved patches
- Can run on Windows instances managed by AWS Systems Manager

### Example SSM Patch Document (Windows)

```json
{
  "name": "PatchWindows",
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

---

## Severity Levels

CVEs on Windows use the same severity concepts as Linux:

| Severity | Typical CVSS | Action |
|----------|--------------|--------|
| **CRITICAL** | 9.0–10.0 | Patch immediately |
| **HIGH** | 7.0–8.9 | Patch soon |
| **MEDIUM** | 4.0–6.9 | Patch in planned window |
| **LOW** | 0.1–3.9 | Patch when convenient |

---

## Project Scope Note

**This AIOps project does not currently support Windows**—it is built for RHEL 8 Linux instances using DNF and `AWS-RunPatchBaseline` with Linux-specific commands.

To extend it for Windows:

1. **Inspector** – Already supports Windows; events would include Windows instance IDs
2. **SSM document** – Add a Windows branch using `AWS-RunPatchBaseline` with Windows parameters
3. **Patch modes** – Define Windows equivalents (e.g., security-only vs all updates)

---

## Best Practices for Windows CVE Management

1. **Enable Inspector** for continuous scanning of Windows instances
2. **Use Patch Manager** with a baseline and maintenance windows
3. **Plan for Patch Tuesday** – Schedule maintenance windows after updates are released
4. **Test updates** in non-production before applying to production
