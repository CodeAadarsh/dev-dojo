# Solution — Grafana OnCall Setup

## 1. OnCall Schedule ConfigMap

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: oncall-schedule
  namespace: dojo-sre-oncall
data:
  schedule_name: "SRE Primary Rotation"
  rotation_type: "weekly"
  members: "alice,bob,carlos"
```

## 2. Escalation Chain ConfigMap

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: oncall-escalation-chain
  namespace: dojo-sre-oncall
data:
  chain_name: "SRE Escalation"
  step_1: "notify_on_call"
  step_1_wait_minutes: "10"
  step_2: "notify_sre_lead"
  step_2_wait_minutes: "10"
  step_3: "notify_engineering_manager"
```

## 3. Webhook Integration ConfigMap

```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: oncall-webhook-integration
  namespace: dojo-sre-oncall
data:
  integration_name: "Prometheus Alertmanager"
  integration_type: "webhook"
  url_path: "/integrations/v1/alertmanager/"
```

## Apply All

```bash
kubectl apply -f schedule.yaml
kubectl apply -f escalation.yaml
kubectl apply -f webhook.yaml
bash verify.sh
```

## Production Context

In a real Grafana OnCall deployment, these configurations would be created via:
- The OnCall UI (Grafana → Alerting → OnCall)
- The OnCall REST API (`POST /api/v1/schedules`, `POST /api/v1/escalation_chains`)
- Terraform with the grafana/grafana provider

The on-call schedule would include actual user IDs from Grafana (not just names), and the escalation chain would reference real user groups and notification policies (Slack DM, PagerDuty, SMS).

For follow-the-sun: create three separate rotations (APAC, EMEA, Americas) with time-restricted layers, combined into one schedule.
