import boto3
import json
import os
import re
from datetime import datetime, timedelta
import uuid

# Clients
bedrock = boto3.client("bedrock-runtime")
ssm = boto3.client("ssm")
dynamodb = boto3.resource("dynamodb")
sns = boto3.client("sns")
sf = boto3.client("stepfunctions")
ec2 = boto3.client("ec2")

# Environment Variables
TABLE_NAME = os.environ["TABLE_NAME"]
MODEL_ID = os.environ["MODEL_ID"]
ENABLE_AUTO_EXECUTE = os.environ.get("ENABLE_AUTO_EXECUTE", "false").lower() == "true"
SSM_DOCUMENT_NAME = os.environ.get("SSM_DOCUMENT_NAME", "AI-Patch-Automation-dev")
SNS_TOPIC_ARN = os.environ["SNS_TOPIC_ARN"]
STATE_MACHINE_ARN = os.environ.get("STATE_MACHINE_ARN")
PATCH_FAILURES_TABLE = os.environ.get("PATCH_FAILURES_TABLE", "")
PATCH_EXECUTIONS_TABLE = os.environ.get("PATCH_EXECUTIONS_TABLE", "")
CVE_BLOCK_TTL_DAYS = int(os.environ.get("CVE_BLOCK_TTL_DAYS", "7"))
PATCH_CORRELATION_MINUTES = int(os.environ.get("PATCH_CORRELATION_MINUTES", "45"))

table = dynamodb.Table(TABLE_NAME)
failures_table = dynamodb.Table(PATCH_FAILURES_TABLE) if PATCH_FAILURES_TABLE else None
executions_table = dynamodb.Table(PATCH_EXECUTIONS_TABLE) if PATCH_EXECUTIONS_TABLE else None


def lambda_handler(event, context):

    print("Received event:", json.dumps(event))

    # If called by Step Functions to execute SSM
    if event.get("action") == "run_ssm":
        return run_ssm(event)

    # Circuit-breaker: EC2 instance state change (stopped)
    if event.get("source") == "aws.ec2" and event.get("detail-type") == "EC2 Instance State-change Notification":
        return handle_ec2_state_change(event)

    # Otherwise, process new CVE from Inspector
    try:
        cve = event.get("detail", {}).get("title", "UNKNOWN")
        severity = event.get("detail", {}).get("severity", "LOW")
        instance_id = event.get("detail", {}).get("resources", [{}])[0].get("id", "i-xxxxxxxxxxxx")
        request_id = str(uuid.uuid4())

        # AI Prompt for Bedrock
        prompt = f"""
You are a security patch decision engine.
Respond ONLY with valid JSON. No explanation.

CVE: {cve}
Severity: {severity}

Return strictly:
{{
  "patch_mode": "baseline|security|full",
  "risk_level": "low|medium|high|critical",
  "auto_execute": true or false
}}
"""

        # Invoke Claude Sonnet via Bedrock
        response = bedrock.invoke_model(
            modelId=MODEL_ID,
            contentType="application/json",
            accept="application/json",
            body=json.dumps({
                "anthropic_version": "bedrock-2023-05-31",
                "max_tokens": 300,
                "messages": [
                    {
                        "role": "user",
                        "content": [
                            {
                                "type": "text",
                                "text": prompt
                            }
                        ]
                    }
                ]
            })
        )

        result = json.loads(response["body"].read())
        decision_text = result["content"][0]["text"]
        print("Raw model output:", decision_text)

        # Extract JSON safely
        json_match = re.search(r"\{.*\}", decision_text, re.DOTALL)
        if json_match:
            decision = json.loads(json_match.group())
        else:
            raise ValueError("No valid JSON returned from model")

    except Exception as e:
        print("Bedrock or parsing error:", str(e))
        decision = {
            "patch_mode": "security",
            "risk_level": "medium",
            "auto_execute": False
        }

    # Store decision in DynamoDB
    try:
        table.put_item(
            Item={
                "cve_id": cve,
                "timestamp": datetime.utcnow().isoformat(),
                "decision": decision,
                "severity": severity,
                "instance_id": instance_id,
                "request_id": request_id
            }
        )
    except Exception as e:
        print("DynamoDB write error:", str(e))

    # Send approval email via SNS
    try:
        approval_payload = {
            "request_id": request_id,
            "cve": cve,
            "instance_id": instance_id,
            "patch_mode": decision.get("patch_mode"),
            "approved": False
        }

        # Step Functions execution
        sf.start_execution(
            stateMachineArn=STATE_MACHINE_ARN,
            name=f"approval-{request_id}",
            input=json.dumps(approval_payload)
        )

        # Send SNS email notification
        sns_message = f"""
AI Patch Decision Requires Approval

CVE: {cve}
Severity: {severity}
Instance: {instance_id}

Patch Mode Suggested: {decision.get("patch_mode")}
Risk Level: {decision.get("risk_level")}

To approve this patch, follow the Step Functions approval workflow.
Execution Request ID: {request_id}
"""
        sns.publish(
            TopicArn=SNS_TOPIC_ARN,
            Subject=f"Approval Required: Patch {cve}",
            Message=sns_message
        )

        print("Approval email sent via SNS.")

    except Exception as e:
        print("SNS or Step Functions error:", str(e))

    return decision


def run_ssm(event):
    """Triggered by Step Functions after approval"""
    try:
        cve = event["cve"]
        instance_id = event["instance_id"]
        patch_mode = event["patch_mode"]

        # Pre-patch check: circuit-breaker - skip if CVE has recent failure
        if failures_table and _cve_has_recent_failure(cve):
            _send_cve_blocked_alert(cve, instance_id)
            return {
                "status": "Blocked",
                "cve": cve,
                "reason": "CVE has recent patch failure; patching halted to prevent cascading failures"
            }

        print(f"Executing SSM Automation for {cve} on {instance_id} with {patch_mode}")

        response = ssm.start_automation_execution(
            DocumentName=SSM_DOCUMENT_NAME,
            Parameters={
                "InstanceId": [instance_id],
                "PatchMode": [patch_mode]
            }
        )

        ssm_execution_id = response.get("AutomationExecutionId", "")

        # Record patch execution for failure correlation
        if executions_table:
            _record_patch_execution(instance_id, cve, patch_mode, ssm_execution_id)

        return {"status": "SSM Execution started", "cve": cve, "execution_id": ssm_execution_id}

    except Exception as e:
        print("SSM Automation error:", str(e))
        return {"status": "Error", "error": str(e)}


def handle_ec2_state_change(event):
    """Circuit-breaker: detect when patched instance fails to come back (stopped)"""
    if not failures_table or not executions_table:
        return {"status": "Circuit-breaker not configured"}

    try:
        detail = event.get("detail", {})
        instance_id = detail.get("instance-id", "")
        state = detail.get("state", "")

        if state != "stopped" or not instance_id:
            return {"status": "Ignored", "reason": "Not a stopped instance"}

        # Check if this instance was recently patched
        cutoff = (datetime.utcnow() - timedelta(minutes=PATCH_CORRELATION_MINUTES)).isoformat()
        response = executions_table.query(
            KeyConditionExpression="instance_id = :iid AND started_at > :cutoff",
            ExpressionAttributeValues={":iid": instance_id, ":cutoff": cutoff}
        )
        items = response.get("Items", [])

        if not items:
            return {"status": "Ignored", "reason": "No recent patch for this instance"}

        # Get instance details for failure record
        instance_type = ""
        ami_id = ""
        try:
            desc = ec2.describe_instances(InstanceIds=[instance_id])
            if desc.get("Reservations"):
                inst = desc["Reservations"][0].get("Instances", [{}])[0]
                instance_type = inst.get("InstanceType", "")
                ami_id = inst.get("ImageId", "")
        except Exception as e:
            print(f"EC2 describe error: {e}")

        # Record failure for each CVE from recent patch
        failed_at = datetime.utcnow().isoformat()
        for item in items:
            cve_id = item.get("cve_id", "UNKNOWN")
            failures_table.put_item(
                Item={
                    "cve_id": cve_id,
                    "failed_at": failed_at,
                    "instance_id": instance_id,
                    "instance_type": instance_type,
                    "ami_id": ami_id,
                    "failure_reason": "instance_stopped_after_patch"
                }
            )
            print(f"Recorded CVE patch failure: {cve_id} on {instance_id}")

        return {"status": "Failure recorded", "instance_id": instance_id, "cves": [i.get("cve_id") for i in items]}

    except Exception as e:
        print("EC2 state change handler error:", str(e))
        return {"status": "Error", "error": str(e)}


def _cve_has_recent_failure(cve_id):
    """Check if CVE has a failure within CVE_BLOCK_TTL_DAYS"""
    cutoff = (datetime.utcnow() - timedelta(days=CVE_BLOCK_TTL_DAYS)).isoformat()
    response = failures_table.query(
        KeyConditionExpression="cve_id = :cve AND failed_at > :cutoff",
        ExpressionAttributeValues={":cve": cve_id, ":cutoff": cutoff}
    )
    return len(response.get("Items", [])) > 0


def _record_patch_execution(instance_id, cve_id, patch_mode, ssm_execution_id):
    """Record patch execution for failure correlation"""
    started_at = datetime.utcnow().isoformat()
    executions_table.put_item(
        Item={
            "instance_id": instance_id,
            "started_at": started_at,
            "cve_id": cve_id,
            "patch_mode": patch_mode,
            "ssm_execution_id": ssm_execution_id
        }
    )
    print(f"Recorded patch execution: {cve_id} on {instance_id} at {started_at}")


def _send_cve_blocked_alert(cve_id, instance_id):
    """Send SNS alert when CVE patching is blocked by circuit-breaker"""
    try:
        message = f"""
CVE Patching Blocked (Circuit-Breaker)

CVE: {cve_id}
Instance: {instance_id}

This CVE has a recent patch failure (instance failed to reboot). Patching has been halted to prevent cascading failures across similar nodes.

To clear the block: Delete the failure record from the cve_patch_failures DynamoDB table for this CVE, or wait {CVE_BLOCK_TTL_DAYS} days for automatic expiry.
"""
        sns.publish(
            TopicArn=SNS_TOPIC_ARN,
            Subject=f"CVE Blocked: {cve_id} (patch failure)",
            Message=message
        )
        print("CVE blocked alert sent via SNS")
    except Exception as e:
        print("SNS blocked alert error:", str(e))