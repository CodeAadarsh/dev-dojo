# Solution: Global Rate Limit 10 req/min

## Edit the ConfigMap

```bash
kubectl edit configmap -n dojo-envoy envoy-rl-config
```

The final envoy.yaml should look like this (uncomment the TODO blocks):

```yaml
http_filters:
  - name: envoy.filters.http.ratelimit
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.ratelimit.v3.RateLimit
      domain: "dojo_domain"
      failure_mode_deny: false
      rate_limit_service:
        grpc_service:
          envoy_grpc:
            cluster_name: ratelimit_cluster
        transport_api_version: V3
  - name: envoy.filters.http.router
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.filters.http.router.v3.Router
```

Add `rate_limits` to the route:

```yaml
routes:
  - match:
      prefix: "/"
    route:
      cluster: echo_rl
    rate_limits:
      - actions:
          - generic_key:
              descriptor_value: "dojo_api"
```

Add the ratelimit cluster:

```yaml
clusters:
  - name: ratelimit_cluster
    type: STRICT_DNS
    connect_timeout: 1s
    http2_protocol_options: {}
    load_assignment:
      cluster_name: ratelimit_cluster
      endpoints:
        - lb_endpoints:
            - endpoint:
                address:
                  socket_address:
                    address: ratelimit
                    port_value: 8081
```

## Restart and Verify

```bash
kubectl rollout restart -n dojo-envoy deployment/envoy-rl
kubectl rollout status -n dojo-envoy deployment/envoy-rl --timeout=60s
bash courses/course-54-envoy-xds/challenges/03-rate-limit-service/verify.sh
```

## Why It Works

The descriptor chain: Envoy extracts `[("generic_key", "dojo_api")]` from the route's `rate_limits` actions. It sends this to the ratelimit service in a `ShouldRateLimit` gRPC call with `domain: dojo_domain`. The ratelimit service matches it against `domain: dojo_domain → key: generic_key, value: dojo_api` and finds the `10 req/MINUTE` limit. It increments the Redis counter. After 10 requests within the minute window, it returns `OVER_LIMIT`. Envoy returns 429 to the client without touching the backend.
