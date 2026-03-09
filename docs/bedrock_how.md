# How Does Bedrock Know About CVEs and What Decisions to Make?

Bedrock decides based on **what you send in the prompt** and **what it learned during training**. It does not look up CVEs in real time.

---

## What the Model Receives

From `handler.py`, the prompt only includes:

```python
CVE: {cve}           # e.g., "CVE-2024-1234"
Severity: {severity} # e.g., "LOW", "MEDIUM", "HIGH", "CRITICAL"
```

So the model gets:
- The CVE identifier
- The severity from Inspector

---

## How It "Knows" About CVEs

1. **Training data** – Claude was trained on public text that includes:
   - CVE descriptions and advisories
   - Security bulletins (e.g., Red Hat, NVD)
   - Vulnerability reports and articles

2. **No live lookup** – The model does **not**:
   - Call NVD, Red Hat, or other CVE databases
   - Get real-time exploitability or patch info
   - Access your environment or asset metadata

3. **Inference from context** – It uses:
   - Its prior knowledge of that CVE (if it appeared in training)
   - The severity you pass in
   - General security practices
   - Patterns in CVE IDs (e.g., year, naming)

---

## How It Decides

The prompt defines the role and output:

```
You are a security patch decision engine.
Return strictly: patch_mode, risk_level, auto_execute
```

So it:
- Treats itself as a "patch decision engine"
- Maps severity and CVE context to `patch_mode` (baseline/security/full)
- Maps severity to `risk_level`
- Chooses `auto_execute` based on risk and common practice

---

## Limitations

| Aspect | What the model has | What it does not have |
|--------|--------------------|------------------------|
| CVE details | Training knowledge | Live NVD/advisory lookup |
| Exploitability | General patterns | Real-time exploit status |
| Asset context | None | Instance role, env, criticality |
| Patch availability | General knowledge | Current patch status |

---

## Summary

Bedrock uses:
1. **CVE ID and severity** from your prompt
2. **Pre-trained knowledge** of CVEs and security practices
3. **The role and output format** you specify

It does not query external CVE databases. For more accurate, up-to-date decisions, you could add a step that fetches CVE details from NVD or Red Hat and includes them in the prompt.
