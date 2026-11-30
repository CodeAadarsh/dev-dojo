# Solution — Incident Runbook: Loki PVC Fix

## 1. Diagnosis

```bash
kubectl get pods -n dojo-sre-loki
# NAME     READY   STATUS    RESTARTS   AGE
# loki-0   0/1     Pending   0          2m

kubectl describe pod loki-0 -n dojo-sre-loki
# Events:
#   Warning  FailedScheduling  pod/loki-0
#   persistentvolumeclaim "loki-storage" not found

kubectl get pvc -n dojo-sre-loki
# No resources found in dojo-sre-loki namespace.
```

## 2. The Fix

Create the missing PVC:

```yaml
apiVersion: v1
kind: PersistentVolumeClaim
metadata:
  name: loki-storage
  namespace: dojo-sre-loki
spec:
  accessModes:
  - ReadWriteOnce
  resources:
    requests:
      storage: 2Gi
```

```bash
kubectl apply -f loki-pvc.yaml
# Wait for Loki to start
kubectl wait pod -l app=loki -n dojo-sre-loki --for=condition=Ready --timeout=120s
```

## 3. runbook.md Template

```markdown
# Loki PVC Missing — Runbook

**Service:** Loki (grafana/loki:3.3.2)
**Namespace:** dojo-sre-loki
**Symptom:** Loki pod stuck in Pending

## Symptoms

- Loki pod status: Pending (never transitions to Running)
- Alert: LokiPodNotReady (if configured)
- No log ingestion visible in Grafana

## Diagnosis

1. `kubectl get pods -n dojo-sre-loki` — confirm pod is in Pending state
2. `kubectl describe pod loki-0 -n dojo-sre-loki` — look for FailedScheduling event
3. `kubectl get pvc -n dojo-sre-loki` — confirm PVC is missing
4. `kubectl get events -n dojo-sre-loki --sort-by=.lastTimestamp` — see the full event stream

## Root Cause

The PersistentVolumeClaim 'loki-storage' was not created before the StatefulSet was deployed.
Kubernetes cannot schedule a pod that references a non-existent PVC.

## Fix

Apply the PVC manifest:

    kubectl apply -f - <<'EOF'
    apiVersion: v1
    kind: PersistentVolumeClaim
    metadata:
      name: loki-storage
      namespace: dojo-sre-loki
    spec:
      accessModes:
      - ReadWriteOnce
      resources:
        requests:
          storage: 2Gi
    EOF

Wait for Loki to start:

    kubectl wait pod -l app=loki -n dojo-sre-loki --for=condition=Ready --timeout=120s

## Prevention

1. Add PVC existence check to the Loki pre-flight checklist
2. Include PVC manifests in the same Helm chart/Kustomize overlay as the StatefulSet
3. Add a CI check that validates all PVCs referenced by StatefulSets exist in the manifest bundle
4. Configure an alert: `kube_pod_status_phase{phase="Pending"} > 0` with a 5-minute window
```

## Write the Runbook and Apply

```bash
mkdir -p ~/.kube-dojo-work/sre-interview/07-incident-runbook
# Write runbook.md from template above
# Apply the PVC fix
kubectl apply -f loki-pvc.yaml
bash verify.sh
```
