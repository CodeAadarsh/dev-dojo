# Global Rate Limit: 10 req/min

The ratelimit service is already deployed and configured with a 10 req/min limit for `generic_key=dojo_api`. Envoy is running but the rate limit filter is not wired to the ratelimit service yet.

## Context

Three things need to be uncommented in `envoy-rl-config`:
1. The `ratelimit` HTTP filter (before the router filter)
2. The `rate_limits` actions on the route (which descriptor to send to ratelimit service)
3. The `ratelimit_cluster` cluster definition (gRPC cluster for the ratelimit service)

The `domain` in the Envoy filter config must match the `domain` in the ratelimit service config (`dojo_domain`). The `descriptor_value` in the route's rate_limits action must match the ratelimit config key (`dojo_api`).

## Steps

1. Edit the ConfigMap: `kubectl edit configmap -n dojo-envoy envoy-rl-config`
2. Uncomment the ratelimit filter, route rate_limits, and ratelimit_cluster
3. Restart Envoy: `kubectl rollout restart -n dojo-envoy deployment/envoy-rl`
4. Run verify.sh (it sends 11 requests and checks the 11th returns 429)

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/03-rate-limit-service/verify.sh
```
