# Challenge 07 — Incident Runbook: Loki PVC Fix

## Situation

Loki is deployed in the `dojo-sre-loki` namespace but it is **not running**. The on-call SRE has been paged. Your job is to:

1. **Diagnose** why Loki is not running
2. **Fix** the issue (apply the fix to the cluster)
3. **Write a runbook** documenting what happened and how to fix it

## Setup

Run `setup.sh`. It deploys a broken Loki installation in `dojo-sre-loki`. Loki is stuck — you need to figure out why.

## Diagnosis Steps

Start with:
```bash
kubectl get pods -n dojo-sre-loki
kubectl describe pod -n dojo-sre-loki
kubectl get pvc -n dojo-sre-loki
kubectl get events -n dojo-sre-loki --sort-by=.lastTimestamp
```

## Your Task

1. **Fix the cluster**: create the missing PersistentVolumeClaim so Loki can start
2. **Write a runbook** at:
   ```
   ~/.kube-dojo-work/sre-interview/07-incident-runbook/runbook.md
   ```

## Runbook Requirements

The `runbook.md` must include these sections:
```
## Symptoms
## Diagnosis
## Root Cause
## Fix
## Prevention
```

## Verification

`verify.sh` checks:
1. `runbook.md` exists and has all required sections
2. The Loki pod in `dojo-sre-loki` is in `Running` state

## Hints

- Loki needs a PVC named `loki-storage` with `ReadWriteOnce` access mode and `2Gi` storage
- The fix is a single `kubectl apply` of a PersistentVolumeClaim manifest
- Loki may take 60–90 seconds to transition to Running after the PVC is bound
