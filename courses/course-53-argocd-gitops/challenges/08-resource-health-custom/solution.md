# Solution — Custom Resource Health Check

## Full Lua Script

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
      hs.message = "Waiting for controller to set status"
      return hs
    end
    local phase = obj.status.phase
    local message = obj.status.message or phase
    if phase == "Running" or phase == "Succeeded" then
      hs.status = "Healthy"
      hs.message = message
    elseif phase == "Pending" then
      hs.status = "Progressing"
      hs.message = message
    elseif phase == "Failed" or phase == "Degraded" then
      hs.status = "Degraded"
      hs.message = message
    else
      hs.status = "Progressing"
      hs.message = "Unknown phase: " .. phase
    end
    return hs
EOF
```

## Verify the Script Is Active

```bash
# Check the key was set
kubectl get cm argocd-cm -n dojo-argocd \
  -o jsonpath='{.data.resource\.customizations\.health\.dojo\.io_DojoApp}' | head -5

# Restart the Application Controller to pick up the new config
kubectl rollout restart statefulset/argocd-application-controller -n dojo-argocd

# After the controller restarts, an Application managing DojoApps will now
# report Degraded if any DojoApp has phase=Failed or phase=Degraded
```

## How ArgoCD Uses the Lua Script

When ArgoCD's Application Controller reconciles an Application and encounters a resource of type `dojo.io/DojoApp`, it:
1. Looks up `resource.customizations.health.dojo.io_DojoApp` in `argocd-cm`
2. Runs the Lua script using GopherLua (a pure-Go Lua 5.1 interpreter)
3. Passes the resource JSON as `obj` (a Lua table)
4. Reads `hs.status` and `hs.message` from the returned table
5. Uses these as the resource's health status in the Application health rollup

## Writing Robust Lua Health Checks

**Always guard against nil:**
```lua
if obj.status == nil then ...  end          -- status not set yet
if obj.status.conditions == nil then ... end  -- no conditions list
```

**Iterate over conditions (if your CRD uses conditions):**
```lua
if obj.status.conditions ~= nil then
  for i, condition in ipairs(obj.status.conditions) do
    if condition.type == "Ready" and condition.status == "False" then
      hs.status = "Degraded"
      hs.message = condition.message
      return hs
    end
  end
end
```

**Test your Lua logic locally:** ArgoCD ships a `resource-healthz` test harness — you can pass a JSON resource and your Lua script to verify the output before applying it to the cluster.

## Key Naming Convention

The ConfigMap key format is: `resource.customizations.health.<group>_<Kind>`

| CRD | Key |
|-----|-----|
| `apps/Deployment` | `resource.customizations.health.apps_Deployment` |
| `batch/Job` | `resource.customizations.health.batch_Job` |
| `dojo.io/DojoApp` | `resource.customizations.health.dojo.io_DojoApp` |

The group uses dots (preserved as-is), but the separator between group and Kind is an underscore.
