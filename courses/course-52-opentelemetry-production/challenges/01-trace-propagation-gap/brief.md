# Challenge 01: Trace Propagation Gap

## Scenario

Two microservices are deployed in the `dojo-otel` namespace: a **frontend** and a **backend**. The frontend generates a valid W3C `traceparent` header for every request it makes to the backend. However, a proxy configuration controls which HTTP headers are forwarded, and `traceparent` is intentionally missing from the allowed list.

The result: the backend sees no trace context, creates a disconnected root span, and the distributed trace is broken.

## Setup

```bash
bash setup.sh
```

Wait ~30 seconds for the pods to reach Running state.

## Your Task

1. Inspect the `proxy-header-config` ConfigMap in `dojo-otel`:

```bash
kubectl get configmap proxy-header-config -n dojo-otel -o yaml
```

2. Notice that `forwarded_headers` lists common headers but omits `traceparent`.

3. Edit the ConfigMap to add `traceparent` to the list:

```bash
kubectl edit configmap proxy-header-config -n dojo-otel
```

Add `traceparent` as a new line under `forwarded_headers`.

4. Wait ~60 seconds for the frontend pod to reload its config and run another iteration.

5. Run the verifier:

```bash
bash verify.sh
```

## Why This Matters

This is one of the most common propagation failures in production: a reverse proxy, API gateway, or load balancer that strips unknown headers. If your nginx, Envoy, or Kong config doesn't explicitly allow-list `traceparent` and `tracestate`, your distributed traces will be broken at every proxy boundary.

The fix in nginx:
```nginx
proxy_set_header traceparent $http_traceparent;
proxy_set_header tracestate $http_tracestate;
proxy_set_header baggage $http_baggage;
```

The fix in Envoy:
```yaml
tracing:
  http:
    name: envoy.tracers.zipkin
    typed_config:
      propagation_mode: ENVOY_MULTI_HEADER  # or B3_SINGLE_HEADER / TRACE_CONTEXT
```
