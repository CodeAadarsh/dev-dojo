# Solution: Trace Propagation Gap

## Root Cause

The `proxy-header-config` ConfigMap's `forwarded_headers` field does not include `traceparent`. The frontend pod reads this config before forwarding headers to the backend, so the W3C `traceparent` header is stripped at the proxy layer.

## Fix

```bash
kubectl edit configmap proxy-header-config -n dojo-otel
```

Change the `forwarded_headers` data from:
```yaml
data:
  forwarded_headers: |
    x-request-id
    content-type
    accept
    authorization
```

To:
```yaml
data:
  forwarded_headers: |
    x-request-id
    content-type
    accept
    authorization
    traceparent
    tracestate
    baggage
```

Adding `tracestate` and `baggage` as well is best practice — `tracestate` carries vendor-specific sampling data, `baggage` carries application-level propagation values.

## Verification

After ~60 seconds, the frontend re-reads the config and starts forwarding the header:

```bash
kubectl get configmap trace-verification-result -n dojo-otel -o jsonpath='{.data}'
# Should show matching frontend_trace_id and backend_trace_id
```

## Production Pattern

In production, audit every proxy/gateway in the request path for `traceparent` forwarding:

| Component | Required Config |
|-----------|----------------|
| nginx | `proxy_set_header traceparent $http_traceparent;` |
| Envoy | `tracing.http.propagation_mode: TRACE_CONTEXT` |
| Kong | `propagation.header_type: w3c` |
| AWS ALB | Native W3C support as of 2023 — enabled by default |
| Cloudflare | Passes through `traceparent` by default |
| HAProxy | `http-request set-header traceparent %[req.hdr(traceparent)]` |
