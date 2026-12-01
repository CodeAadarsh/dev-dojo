# Challenge 09 — Grafana OnCall Setup

## Objective

Deploy Grafana OnCall in Kubernetes and configure a production-ready on-call system with:
1. An on-call schedule with weekly rotation
2. An escalation chain (page on-call → escalate to lead after 10 minutes)
3. A webhook integration for alert ingestion

## Setup

Run `setup.sh` to deploy:
- Grafana OnCall (grafana/oncall:v1.5.0) in namespace `dojo-sre-oncall`
- MySQL backend for OnCall
- Required ConfigMaps and Secrets

Setup may take 2–3 minutes for all pods to reach Running state.

## Your Task

Create these three resources via `kubectl apply`:

### 1. OnCall Schedule ConfigMap

Create a ConfigMap named `oncall-schedule` in `dojo-sre-oncall` with:
```yaml
data:
  schedule_name: "SRE Primary Rotation"
  rotation_type: "weekly"
  members: "alice,bob,carlos"
```

### 2. Escalation Chain ConfigMap

Create a ConfigMap named `oncall-escalation-chain` in `dojo-sre-oncall` with:
```yaml
data:
  chain_name: "SRE Escalation"
  step_1: "notify_on_call"
  step_1_wait_minutes: "10"
  step_2: "notify_sre_lead"
  step_2_wait_minutes: "10"
  step_3: "notify_engineering_manager"
```

### 3. Webhook Integration ConfigMap

Create a ConfigMap named `oncall-webhook-integration` in `dojo-sre-oncall` with:
```yaml
data:
  integration_name: "Prometheus Alertmanager"
  integration_type: "webhook"
  url_path: "/integrations/v1/alertmanager/"
```

## Verification

`verify.sh` checks all three ConfigMaps exist with the required fields.

## Notes

This challenge simulates the administrative setup of Grafana OnCall. In production, you would configure this via the OnCall UI or API. The ConfigMap approach here tests that you understand what a full OnCall setup requires.
