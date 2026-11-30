# Circuit Breaking & Outlier Detection

A microservice that starts returning slow responses or errors should be isolated — not just retried — before it cascades a failure across the entire call graph. Envoy provides two complementary mechanisms: **circuit breaking** (a static threshold that limits how much load you send) and **outlier detection** (a dynamic mechanism that ejects unhealthy endpoints based on observed error rates). This module covers both, their interaction, and the panic threshold that overrides them when the cluster is globally degraded.

---

## 1. Circuit Breaking

Circuit breaking in Envoy is not the classic Hystrix open/half-open/closed state machine. Envoy's circuit breakers are **concurrent resource limits** per cluster, enforced at the connection pool level:

| Threshold | What it limits | Default |
|-----------|---------------|---------|
| `max_connections` | Active TCP connections to all endpoints in the cluster | 1024 |
| `max_pending_requests` | Requests queued waiting for a connection | 1024 |
| `max_requests` | Active requests in-flight (HTTP/2 concurrent streams) | 1024 |
| `max_retries` | Active retries in-flight | 3 |

When a threshold is exceeded, new requests that would breach it are **immediately rejected** with a 503 and the `upstream_cx_overflow` or `upstream_rq_pending_overflow` counter increments. There is no "half-open" state — the circuit closes as soon as in-flight counts drop below the threshold.

```yaml
clusters:
  - name: payment_service
    connect_timeout: 1s
    type: EDS
    eds_cluster_config:
      service_name: payment_service
    circuit_breakers:
      thresholds:
        - priority: DEFAULT
          max_connections: 100
          max_pending_requests: 50
          max_requests: 200
          max_retries: 5
          track_remaining: true  # enables the cx_remaining gauge stat
        - priority: HIGH
          max_connections: 200
          max_pending_requests: 100
          max_requests: 400
          max_retries: 10
```

The `priority: HIGH` threshold applies to requests marked with `x-envoy-upstream-rq-priority: HIGH`. Use HIGH priority for health-critical traffic (health checks, auth calls) that should not be circuit-broken at the same threshold as normal traffic.

---

## 2. Stats for Circuit Breaker Monitoring

When `track_remaining: true`:

| Stat | Meaning |
|------|---------|
| `cluster.<name>.circuit_breakers.default.cx_open` | 1 if max_connections is exceeded |
| `cluster.<name>.circuit_breakers.default.rq_open` | 1 if max_requests is exceeded |
| `cluster.<name>.circuit_breakers.default.rq_pending_open` | 1 if max_pending_requests exceeded |
| `cluster.<name>.circuit_breakers.default.cx_remaining` | Connection budget remaining |
| `cluster.<name>.circuit_breakers.default.rq_remaining` | Request budget remaining |
| `cluster.<name>.upstream_cx_overflow` | Total connections rejected (counter) |
| `cluster.<name>.upstream_rq_pending_overflow` | Total requests dropped while pending |

Alert on `upstream_cx_overflow > 0` — it means your circuit breaker is actively shedding load, which is either correct behavior (backend is overloaded) or a misconfigured threshold.

---

## 3. Outlier Detection

While circuit breaking limits total load, **outlier detection** (Envoy's implementation of Hystrix's "bulkhead" pattern + automatic ejection) removes individual unhealthy endpoints from the load balancer rotation.

Outlier detection works by tracking per-endpoint error signals and ejecting endpoints that exceed thresholds:

```yaml
clusters:
  - name: api_cluster
    outlier_detection:
      consecutive_5xx: 5           # eject after 5 consecutive 5xx responses
      consecutive_gateway_failure: 3  # eject after 3 connection failures
      interval: 10s                # evaluation interval for percentage-based ejection
      base_ejection_time: 30s      # first ejection duration
      max_ejection_percent: 50     # never eject more than 50% of endpoints
      enforcing_consecutive_5xx: 100   # 100% = always eject on threshold breach
      enforcing_success_rate: 100      # 100% = enforce success rate ejection
      success_rate_minimum_hosts: 3    # only use success rate ejection with >= 3 hosts
      success_rate_request_volume: 100 # minimum requests before evaluating success rate
      success_rate_stdev_factor: 1900  # ejection threshold: mean - (stdev * factor/1000)
```

---

## 4. Ejection Mechanics

When an endpoint is ejected:
1. It is removed from the active load balancer pool
2. No new requests are sent to it for `base_ejection_time × ejection_count` (exponential back-off)
3. After the ejection period, the endpoint is probed again (re-inserted into the pool)
4. If it fails again, it is ejected for `base_ejection_time × 2`, then `× 4`, etc., up to `max_ejection_time`

The `max_ejection_percent` guard prevents total cluster failure: if 50% of endpoints are already ejected, the outlier detector stops ejecting even if remaining endpoints are also failing. Without this, a cascade failure could eject all endpoints and make the circuit breaker irrelevant.

```
3 endpoints: A, B, C
max_ejection_percent: 50 → max 1 endpoint ejected (floor(3 * 0.5) = 1)

A returns 500, 500, 500, 500, 500 (consecutive_5xx = 5) → A ejected
B returns 500, 500, 500, 500, 500 → ejection would exceed max_ejection_percent → B stays in pool
```

---

## 5. Success Rate Ejection

The consecutive 5xx detector only catches endpoints that are **consistently** failing. An endpoint that returns errors intermittently (e.g., 30% error rate while others have 2%) is caught by **success rate ejection**:

1. At each `interval`, Envoy computes the mean and standard deviation of success rates across all endpoints with `>= success_rate_request_volume` requests
2. Any endpoint whose success rate is below `mean - (stdev * success_rate_stdev_factor/1000)` is ejected
3. With `success_rate_stdev_factor: 1900`, the threshold is `mean - 1.9 * stdev`

This is a statistical outlier test — it only makes sense with multiple endpoints. With `success_rate_minimum_hosts: 3`, Envoy requires at least 3 healthy endpoints before applying success rate ejection (otherwise the stddev is meaningless).

---

## 6. Panic Threshold

The panic threshold is the most dangerous and least understood Envoy feature. When the percentage of **healthy endpoints** in a cluster falls below `panic_threshold` (default: 50%), Envoy **ignores health status** and routes to all endpoints — including ejected ones.

```
Cluster with 10 endpoints:
  panic_threshold: 50 (default)

Normal: 8 healthy, 2 ejected → 80% healthy → Envoy routes only to 8
Panic:  4 healthy, 6 ejected → 40% healthy → Envoy routes to all 10 (ignores ejections)
```

Rationale: if more than half the cluster is "unhealthy," the health checks are probably wrong (misconfigured, too strict) rather than the endpoints actually being dead. Routing to all endpoints is preferable to routing to 40% of them and potentially overloading the remaining healthy ones.

This is a double-edged sword: a flapping health check can cause the panic threshold to trigger, sending traffic to actually-down endpoints. Set `panic_threshold: 0` to disable it in clusters where you trust your health checks:

```yaml
common_lb_config:
  healthy_panic_threshold:
    value: 0  # never panic; respect ejections even if 100% are ejected
```

---

## 7. Interaction Between Circuit Breaking and Outlier Detection

They operate independently and stack:

```
Incoming requests
      │
      ▼
Circuit Breaker check
(is max_requests / max_connections exceeded?)
      │  yes → 503 immediately (cx_overflow)
      │  no  ↓
      ▼
Load Balancer
(select endpoint from healthy, non-ejected pool)
      │
      ▼
Outlier Detection tracking
(record success/failure for selected endpoint)
      │  consecutive failures → eject endpoint
      ▼
Upstream connection
```

Circuit breaking protects the cluster globally. Outlier detection protects the cluster from bad individual endpoints. Use both together: circuit breaking as the last-resort load shed, outlier detection as the continuous health management.

---

## Debugging

| Symptom | Stat to check |
|---------|--------------|
| Requests returning 503 without hitting the upstream | `cluster.X.upstream_cx_overflow` or `upstream_rq_pending_overflow` |
| One upstream pod constantly receiving 0 requests | `cluster.X.outlier_detection.ejections_active` > 0; check `/clusters` for endpoint health |
| Panic threshold triggered, traffic going to down endpoints | `cluster.X.lb_healthy_panic` counter; check `healthy_panic_threshold` config |
| Ejection not happening despite consistent 5xx | Check `consecutive_5xx` and `enforcing_consecutive_5xx` values; check `max_ejection_percent` isn't already hit |

```bash
# Check outlier detection state via admin
kubectl exec -n dojo-envoy envoy-pod -- wget -qO- localhost:9901/clusters | grep outlier
```

---

## Checkpoint

**1. What is the difference between Envoy's circuit breaker and the Hystrix open/closed state machine?**

Envoy's circuit breaker is a concurrent resource limit — it rejects requests when the number of active connections, pending requests, or concurrent requests exceeds a static threshold. It has no open/half-open/closed states. It "opens" when the counter exceeds the limit and "closes" immediately when in-flight counts drop below. Hystrix's state machine opens after a percentage of calls fail, then enters half-open to probe recovery, then re-closes. Envoy instead uses outlier detection for the "is this endpoint healthy" question.

**2. What does `max_ejection_percent: 50` protect against?**

It prevents the outlier detector from ejecting so many endpoints that the cluster becomes effectively down. If 50% are already ejected, further ejections stop even if the remaining endpoints continue to fail. Without this guard, a cascading failure (all endpoints bad) would eject every endpoint, leaving the circuit breaker with no pool to serve requests from — a total outage instead of degraded performance.

**3. Explain the panic threshold. When does it trigger, and what does Envoy do when it triggers?**

The panic threshold triggers when the percentage of healthy (non-ejected) endpoints falls below the configured value (default 50%). When triggered, Envoy ignores health status and routes to all endpoints, including ejected ones. The rationale: if more than half the cluster is "unhealthy," the health system is probably misconfigured, not the endpoints — routing to all is better than routing to <50%.

**4. What are the two outlier detection mechanisms? When does each apply?**

Consecutive 5xx / consecutive gateway failure: triggers when a single endpoint returns N consecutive errors. Fast to trigger; catches clearly broken endpoints. Success rate: triggers when a single endpoint's success rate is statistically lower than the cluster mean by more than `stdev_factor`. Requires at least `minimum_hosts` endpoints and `request_volume` calls per endpoint. Catches intermittent failures that never trigger consecutive checks.

**5. What is `track_remaining: true` on a circuit breaker threshold? What stat does it enable?**

`track_remaining: true` enables gauge stats tracking the remaining budget before the threshold is hit: `circuit_breakers.default.cx_remaining` (connection budget remaining) and `rq_remaining` (request budget remaining). Without `track_remaining`, you only see the overflow counter after the threshold is already breached — with it, you can alert before the breach.

➡ Next up: **Rate Limiting** — global ratelimit service, descriptor model, local token bucket, and sliding window.
