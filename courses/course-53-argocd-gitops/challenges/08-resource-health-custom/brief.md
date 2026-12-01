# Custom Resource Health Check

The platform team deployed a custom `DojoApp` CRD to manage application lifecycle. The CRD's controller sets `.status.phase` to `Running`, `Pending`, `Degraded`, `Failed`, or `Succeeded`. But ArgoCD has no built-in knowledge of `DojoApp` — it defaults all custom resources to `Healthy` regardless of their actual phase. A `DojoApp` with `phase: Failed` shows as `Healthy` in ArgoCD.

This creates a dangerous situation: ArgoCD's Application health shows `Healthy` even when every DojoApp in the Application is broken. Operators trust ArgoCD's health status and miss production incidents.

The fix: a custom Lua health check registered in `argocd-cm` that maps `DojoApp.status.phase` to ArgoCD health statuses.

## Context

`setup.sh` has:
1. Installed ArgoCD in `dojo-argocd`
2. Created the `DojoApp` CRD (group: `dojo.io`, version: `v1`)
3. Created three DojoApp instances in `dojo-apps` namespace with different phases:
   - `app-running` → `phase: Running`
   - `app-failed` → `phase: Failed`
   - `app-degraded` → `phase: Degraded`

## Mission

Add a custom Lua health check to `argocd-cm` for the `DojoApp` CRD.

The ConfigMap key format: `resource.customizations.health.<group>_<kind>`
For DojoApp: `resource.customizations.health.dojo.io_DojoApp`

**Required phase mapping:**

| `status.phase` | ArgoCD health |
|---------------|--------------|
| `Running` | `Healthy` |
| `Succeeded` | `Healthy` |
| `Pending` | `Progressing` |
| `Degraded` | `Degraded` |
| `Failed` | `Degraded` |
| missing | `Progressing` |

## Lua Health Check API

ArgoCD passes the resource object as `obj`. Your script must set `hs.status` and `hs.message` and return `hs`.

```lua
local hs = {}
local phase = ""
if obj.status ~= nil and obj.status.phase ~= nil then
  phase = obj.status.phase
end
-- your logic here
return hs
```

## Apply to argocd-cm

```bash
kubectl patch cm argocd-cm -n dojo-argocd --type merge -p '{
  "data": {
    "resource.customizations.health.dojo.io_DojoApp": "local hs = {}\nif obj.status == nil or obj.status.phase == nil then\n  hs.status = \"Progressing\"\n  hs.message = \"Waiting for status\"\n  return hs\nend\nlocal phase = obj.status.phase\nif phase == \"Running\" or phase == \"Succeeded\" then\n  hs.status = \"Healthy\"\nelseif phase == \"Pending\" then\n  hs.status = \"Progressing\"\nelseif phase == \"Failed\" or phase == \"Degraded\" then\n  hs.status = \"Degraded\"\nelse\n  hs.status = \"Progressing\"\nend\nhs.message = obj.status.message or phase\nreturn hs\n"
  }
}'
```

Or use a here-doc for readability — apply the full ConfigMap:

```bash
kubectl apply -n dojo-argocd -f - <<'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: argocd-cm
  namespace: dojo-argocd
  labels:
    app.kubernetes.io/name: argocd-cm
    app.kubernetes.io/part-of: argocd
data:
  resource.customizations.health.dojo.io_DojoApp: |
    local hs = {}
    if obj.status == nil or obj.status.phase == nil then
      hs.status = "Progressing"
      hs.message = "Waiting for status"
      return hs
    end
    local phase = obj.status.phase
    if phase == "Running" or phase == "Succeeded" then
      hs.status = "Healthy"
    elseif phase == "Pending" then
      hs.status = "Progressing"
    elseif phase == "Failed" or phase == "Degraded" then
      hs.status = "Degraded"
    else
      hs.status = "Progressing"
    end
    hs.message = obj.status.message or phase
    return hs
EOF
```

## Verify the Custom Key Was Set

```bash
kubectl get cm argocd-cm -n dojo-argocd \
  -o jsonpath='{.data.resource\.customizations\.health\.dojo\.io_DojoApp}'
```

## Verify

```bash
bash courses/course-53-argocd-gitops/challenges/08-resource-health-custom/verify.sh
```
