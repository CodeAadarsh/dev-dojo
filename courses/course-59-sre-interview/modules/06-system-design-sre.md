# Module 6 — System Design for SRE

## Why This Module Matters

SRE system design questions are distinct from SWE system design questions. The interviewer expects you to design *reliability mechanisms* — not just the happy path. You should be designing failure modes, not features.

---

## SRE-Specific Design Checklist

Before presenting any system design, verify you have covered:

1. **SLO definition:** What is the availability target? What is the latency p99 target?
2. **Failure modes:** What breaks? What is the user impact of each failure?
3. **Graceful degradation:** When component X fails, does the system return a degraded response or hard-fail?
4. **Retry policy:** Exponential backoff with jitter, max retries, deadline propagation.
5. **Idempotency:** Can every write operation be safely retried without side effects?
6. **Circuit breakers:** What prevents cascading failure when a downstream is slow?
7. **Observability:** How will you know when this breaks in production?
8. **Data durability:** What is the RPO and RTO for each data store?
9. **Multi-region:** Is the design AZ-resilient? Region-resilient?
10. **Chaos readiness:** Which components can you inject failure into to test the design?

---

## Retries and Exponential Backoff

Retries must be implemented carefully. Naive retries amplify load on a struggling service.

**Base retry policy:**
```
attempt 1: immediate
attempt 2: base_delay × 2^1 + jitter
attempt 3: base_delay × 2^2 + jitter
attempt 4: base_delay × 2^3 + jitter
max_attempts: 4 (configurable per dependency)
max_delay: 32s (cap the exponential)
jitter: uniform(0, base_delay) to desynchronize retries
```

**When to retry vs. not:**
- Retry: 500 (transient), 503 (overloaded), network timeout, connection refused
- Do not retry: 400 (client error), 401 (auth failure), 404 (not found), 409 (conflict)
- Retry with idempotency check: 429 (rate limited — back off and check if request was processed)

**Deadline propagation:** Each service call should carry a deadline. Retries must respect the remaining deadline, not reset it. If the caller gave 500ms and you've used 400ms, your retry window is 100ms, not another full 500ms.

---

## Idempotency

A write operation is idempotent if applying it multiple times produces the same result as applying it once. This is mandatory for safe retries.

**Idempotency key pattern:**
```
POST /v1/payments
{
  "idempotency_key": "order-12345-attempt-1",
  "amount": 50000,
  "currency": "INR"
}
```

The server:
1. Hashes the idempotency key
2. Checks the idempotency store (Redis with TTL = 24h)
3. If key exists: return the stored result (do not re-execute)
4. If key absent: execute the transaction, store the result, return it

The idempotency store must be durable enough to survive a restart but can have a short TTL (24h is typical for payments, 1h for most APIs).

**Non-idempotent pitfalls:**
- Sending an email notification on every retry
- Incrementing a counter on every request
- Generating a new order ID on every attempt
- Writing to a Kafka topic on every retry (deduplicate downstream with consumer-side idempotency)

---

## Circuit Breakers

A circuit breaker prevents a slow or failing dependency from cascading failure through your service.

**States:**
- **Closed:** Normal. All requests flow through. Track error rate.
- **Open:** Tripped. All requests fail immediately (no waiting for timeout). After a timeout window, transition to Half-Open.
- **Half-Open:** Trial mode. Allow one request through. If it succeeds, close. If it fails, re-open.

**Configuration:**
```
consecutive_errors_threshold: 5       # Open after 5 consecutive errors
error_rate_threshold: 50%             # Or when error rate > 50% over last 10 requests
open_duration: 30s                    # Stay open for 30s, then try half-open
success_in_half_open_to_close: 2      # Need 2 successes in half-open to close
```

**In Envoy (used heavily at Uber):**
```yaml
outlier_detection:
  consecutive_5xx: 5
  interval: 10s
  base_ejection_time: 30s
  max_ejection_percent: 100
```

**Fallback behavior when open:**
- For read operations: return cached data (stale-while-revalidate)
- For non-critical writes: queue and replay later
- For critical transactions: return a user-facing "service temporarily unavailable" with a retry-after header

---

## Multi-Region Active-Active

Active-active means multiple regions simultaneously serve production traffic. No single primary. This is the gold standard for 99.99%+ availability.

**Requirements:**
1. **Conflict-free data model:** Writes in two regions to the same record create conflicts. Use CRDTs or last-writer-wins with vector clocks.
2. **Global load balancing:** Anycast DNS or GeoDNS routes users to the nearest region. Latency-based routing.
3. **Replication lag tolerance:** Reads may be stale by the replication lag (typically 50–200ms cross-region). Design for eventual consistency or use strong consistency for critical paths (at higher latency cost).
4. **Failure detection:** Cross-region health checks with <30s detection time. Automated traffic failover without human intervention.
5. **Split-brain prevention:** Each region must function independently if the inter-region link fails. Avoid cross-region locks for the happy path.

**Regional routing strategy:**
- Payments: strong consistency required → route user to their home region, replicate asynchronously
- Feed/timeline: eventual consistency acceptable → serve from nearest replica
- Authentication: consistency required → global token validation (Uber's approach: JWT tokens validated locally, no cross-region DB read)

**Chaos test for multi-region:** Inject packet loss on the inter-region link (50ms additional latency + 1% drop). System must degrade gracefully, not fail completely.

---

## Chaos Engineering Integration

Chaos engineering is not random failure injection. It is the science of building confidence in a system's ability to withstand turbulent conditions.

**Chaos experiment lifecycle:**
1. **Hypothesis:** "If the payments-db replica fails, the primary will serve all reads with <50% latency increase."
2. **Blast radius:** Define the scope. Limit to canary environment or 1% of production traffic initially.
3. **Abort conditions:** Define when to stop. If error rate >5%, kill the experiment.
4. **Execute:** Inject the failure (kill pod, inject latency, corrupt network).
5. **Observe:** Did the system behave as hypothesized?
6. **Fix:** If not, file a reliability bug and fix before expanding the blast radius.

**Common chaos experiments for SRE interviews:**
- Kill a database replica pod → test automatic failover
- Inject 500ms latency on a service dependency → test circuit breaker tripping
- Kill half the pods in a deployment → test K8s self-healing speed
- Exhaust disk on one node → test graceful degradation and alerting
- Flood a service with traffic 2× capacity → test autoscaling and backpressure

**Chaos Mesh** (K8s-native): Inject pod kills, network delay, and disk I/O errors via CRDs. Used in kube-dojo courses.

---

## Designing for 99.99% — The Math

```
99.99% = 52.56 minutes/year of allowed downtime
99.9%  = 8.76 hours/year
99%    = 3.65 days/year
```

To achieve 99.99%:
- Each dependency must have SLO ≥ 99.99%, OR
- Dependencies must be isolated so a failure in one does not cascade

For N independent services each at 99.9%:
```
system_availability = product(individual_availability)
3 services at 99.9% = 0.999 × 0.999 × 0.999 = 99.7%
```

This is why microservice chains at scale naturally degrade availability — each hop is a multiplication. SRE counters this with:
1. Circuit breakers (failure isolation)
2. Fallback responses (degrade gracefully)
3. Async processing (decouple write from read path)
4. Event sourcing (replay and recover without cascading reads)

---

## Common Interview Questions — Module 6

**Q: How would you design a payment gateway for 99.99% availability?**
A: I think about it in four layers. First, every external call gets idempotency keys so retries are safe. Second, circuit breakers on every downstream dependency — bank APIs, fraud service, notification service — with explicit fallback behavior when open. Third, an event-sourced write path: instead of synchronous DB writes, write to a Kafka topic and have the DB consumer process idempotently. Fourth, multi-AZ deployment with automatic failover. For 99.99%, I'd add active-active across two regions for the transaction initiation path, with strong consistency enforced by routing each user session to their home region. I'd design the chaos tests for each of these layers before shipping.

**Q: What's the difference between graceful degradation and circuit breaking?**
A: Graceful degradation is the user-facing behavior: when a component fails, the system returns a reduced-quality response rather than an error. Circuit breaking is the technical mechanism that makes that possible: it detects that a dependency is failing and stops sending requests to it, allowing the service to return the fallback response without accumulating timeouts.

**Q: How do you prevent retry storms?**
A: Three controls. Exponential backoff with jitter ensures retries from thousands of clients are spread over time rather than synchronized. Circuit breakers prevent retries from ever reaching a failing service. Rate limiting at the ingress layer caps total retry volume. For large-scale systems I also add a bulkhead pattern: cap the number of concurrent outstanding retries per destination so a storm to service A doesn't consume all the connection pool capacity shared with service B.
