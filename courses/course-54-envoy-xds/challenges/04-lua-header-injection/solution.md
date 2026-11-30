# Solution: Lua Filter x-request-id Injection

## Edit the ConfigMap

```bash
kubectl edit configmap -n dojo-envoy envoy-lua-config
```

Replace the stub `envoy_on_request` function:

```lua
function envoy_on_request(request_handle)
  local id = request_handle:headers():get("x-request-id")
  if id == nil or id == "" then
    local rand_val = math.random(100000000, 999999999)
    request_handle:headers():add("x-request-id", "dojo-" .. tostring(rand_val))
  end
end

function envoy_on_response(response_handle)
end
```

## Restart and Verify

```bash
kubectl rollout restart -n dojo-envoy deployment/envoy-lua
kubectl rollout status -n dojo-envoy deployment/envoy-lua --timeout=60s
bash courses/course-54-envoy-xds/challenges/04-lua-header-injection/verify.sh
```

## Manual Test

```bash
ENVOY_POD=$(kubectl get pod -n dojo-envoy -l app=envoy-lua -o jsonpath='{.items[0].metadata.name}')
# Request WITHOUT x-request-id header:
kubectl exec -n dojo-envoy "$ENVOY_POD" -- wget -qO- localhost:10000/ | grep -i x-request-id
# Expected: "x-request-id": "dojo-<number>"

# Request WITH x-request-id already set (should not be overwritten):
kubectl exec -n dojo-envoy "$ENVOY_POD" -- wget -qO- --header="x-request-id: my-id-123" localhost:10000/ | grep -i x-request-id
# Expected: "x-request-id": "my-id-123"
```

## Why It Works

`request_handle:headers():get("x-request-id")` returns nil if the header is absent (not an empty string). The nil check `id == nil or id == ""` covers both cases. `headers():add()` appends a new header instance; since the header was absent, this correctly adds it once. The echo server reflects all request headers it receives, so the injected header appears in the response body.
