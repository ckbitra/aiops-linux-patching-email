# Total Cost Estimate: AIOps Linux Patching for 1,000 Hosts

This document provides a monthly cost estimate for running the AIOps Linux Patching workflow across **1,000 EC2 hosts**. All prices are for **US East (N. Virginia)** unless noted. Pricing reflects current AWS rates as of 2025; verify at [AWS Pricing Calculator](https://calculator.aws/).

---

## Usage Assumptions


| Parameter                           | Value | Notes                                        |
| ----------------------------------- | ----- | -------------------------------------------- |
| **Hosts**                           | 1,000 | RHEL 8 EC2 instances with SSM agent          |
| **Findings per host per month**     | 2     | Average CVE findings triggering the workflow |
| **Total workflow executions/month** | 2,000 | 1,000 hosts × 2 findings                     |
| **Approval rate**                   | 70%   | Share of findings approved for patching      |
| **Approved patches/month**          | 1,400 | 2,000 × 70%                                  |


---

## Cost Breakdown by Service

### 1. Amazon Inspector 2


| Item                                | Calculation                       | Monthly Cost  |
| ----------------------------------- | --------------------------------- | ------------- |
| EC2 instance scanning (agent-based) | 1,000 instances × $1.258/instance | **$1,258.00** |


*Source: [Inspector Pricing](https://aws.amazon.com/inspector/pricing/). Agent-based scanning with SSM agent. Agentless scanning is $1.75/instance.*

---

### 2. Amazon Bedrock (Claude)


| Item                             | Calculation                                                                          | Monthly Cost |
| -------------------------------- | ------------------------------------------------------------------------------------ | ------------ |
| AI inference (Claude 3.5 Sonnet) | 2,000 calls × ~325 tokens/call × ($6 input + $30 output per 1M tokens, ~80/20 split) | **~$8.00**   |


*Estimate: ~250 input + ~75 output tokens per decision. Input: $6/1M; Output: $30/1M. Actual model may vary (e.g., Claude 4.5).*

---

### 3. AWS Lambda


| Item         | Calculation                                             | Monthly Cost |
| ------------ | ------------------------------------------------------- | ------------ |
| Invocations  | 3,400 total (2,000 initial + 1,400 from Step Functions) | **~$0.01**   |
| Duration     | 3,400 × 5 sec × 128 MB ≈ 2,176 GB-sec                   | **~$0.04**   |
| **Subtotal** |                                                         | **~$0.05**   |


*First 1M requests/month free. $0.20 per 1M requests; $0.0000166667 per GB-second (128 MB).*

---

### 4. Amazon DynamoDB (On-Demand)


| Item         | Calculation                   | Monthly Cost |
| ------------ | ----------------------------- | ------------ |
| Writes       | 2,000 PutItem (1 per finding) | **~$0.001**  |
| Storage      | ~1 MB (2,000 items × ~0.5 KB) | **~$0.00**   |
| **Subtotal** |                               | **~$0.01**   |


*$0.625 per million writes; $0.125 per million reads; $0.25/GB storage. First 25 GB free.*

---

### 5. Amazon SNS


| Item             | Calculation                      | Monthly Cost |
| ---------------- | -------------------------------- | ------------ |
| Email deliveries | 2,000 notifications × $2.00/100k | **~$0.04**   |


*$2.00 per 100,000 email deliveries. First 1,000 free.*

---

### 6. AWS Step Functions


| Item              | Calculation                                           | Monthly Cost |
| ----------------- | ----------------------------------------------------- | ------------ |
| State transitions | 2,000 executions × 3 transitions = 6,000 (4,000 free) | **~$0.05**   |


*$0.000025 per state transition. 4,000 free/month.*

---

### 7. Amazon EventBridge


| Item   | Calculation                | Monthly Cost |
| ------ | -------------------------- | ------------ |
| Events | 2,000 (AWS service events) | **$0.00**    |


*AWS management/service events (e.g., Inspector) are free for ingestion and same-account delivery.*

---

### 8. AWS Systems Manager Automation


| Item             | Calculation                                                     | Monthly Cost |
| ---------------- | --------------------------------------------------------------- | ------------ |
| Automation steps | 1,400 runs × 3 steps (createImage, branch, patch) = 4,200 steps | **$8.40**    |


*$0.002 per step. Run Command itself has no additional charge.*

---

### 9. EBS Snapshots (AMI Backup)


| Item             | Calculation                                           | Monthly Cost |
| ---------------- | ----------------------------------------------------- | ------------ |
| Snapshot storage | 1,400 AMIs × 30 GB × $0.05/GB-month × (7/30) days avg | **~$490**    |


*Assumes 30 GB average disk, 7-day retention before cleanup. Full-month retention would be ~$2,100. $0.05/GB-month for snapshots.*

---

## Summary: Monthly Cost


| Service                    | Monthly Cost   |
| -------------------------- | -------------- |
| Amazon Inspector 2         | $1,258.00      |
| EBS Snapshots (AMI backup) | $490.00        |
| SSM Automation             | $8.40          |
| Amazon Bedrock             | $8.00          |
| Step Functions             | $0.05          |
| Lambda                     | $0.05          |
| SNS                        | $0.04          |
| DynamoDB                   | $0.01          |
| EventBridge                | $0.00          |
| **Total**                  | **~$1,764.55** |


---

## Cost per Host


| Metric                    | Value       |
| ------------------------- | ----------- |
| **Monthly cost per host** | **~$1.76**  |
| **Annual cost per host**  | **~$21.17** |


---

## Cost Sensitivity


| Scenario                | Change           | Approx. Impact      |
| ----------------------- | ---------------- | ------------------- |
| 0.5 findings/host/month | Lower volume     | Total ~$1,390       |
| 5 findings/host/month   | Higher volume    | Total ~$2,500+      |
| 100% approval rate      | More patches     | +$4 SSM, +$120 EBS  |
| No AMI backup           | Skip createImage | −$490, −2 steps/run |
| Agentless Inspector     | No SSM agent     | +$492 (Inspector)   |


---

## Notes

1. **Inspector** is the largest cost (~83%). Consider volume discounts or reserved capacity if available.
2. **EBS snapshots** depend on retention. Deleting AMIs after validation reduces cost.
3. **Bedrock** cost depends on model and token usage; Claude 4.x may differ.
4. **SSM Run Command** (baseline, security, full patch steps) has no extra charge beyond Automation steps.
5. **Data transfer** within the same region is typically free; cross-region would add cost.
6. **IAM, CloudWatch Logs** (Lambda, Step Functions) are not included; expect a few dollars for logs.

---

## References

- [Amazon Inspector Pricing](https://aws.amazon.com/inspector/pricing/)
- [Amazon Bedrock Pricing](https://aws.amazon.com/bedrock/pricing/)
- [AWS Lambda Pricing](https://aws.amazon.com/lambda/pricing/)
- [Amazon DynamoDB Pricing](https://aws.amazon.com/dynamodb/pricing/)
- [Amazon SNS Pricing](https://aws.amazon.com/sns/pricing/)
- [AWS Step Functions Pricing](https://aws.amazon.com/step-functions/pricing/)
- [AWS Systems Manager Pricing](https://aws.amazon.com/systems-manager/pricing/)
- [AWS Pricing Calculator](https://calculator.aws/)

