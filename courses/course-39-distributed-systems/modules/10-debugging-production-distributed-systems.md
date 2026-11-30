# Debugging Production Distributed Systems

On December 7, 2021, AWS experienced a catastrophic outage in us-east-1 that lasted most of the working day. The proximate cause was a network configuration change that overwhelmed internal DNS resolvers. But the incident post-mortem identified a deeper pattern: **metastability** — the system had been in a subtly degraded state for hours before the visible outage, with internal retry storms and slow DNS responses that individually looked benign but collectively pushed the system into a phase transition. By the time engineers noticed, the system was in a runaway feedback loop that standard remediation couldn't break without a full restart of key services.

This module is about debugging these hard problems: distributed tracing for causal analysis, tail latency patterns, metastable failures, cascading failures, and the production techniques that actually help — load shedding, backpressure, circuit breakers, and bulkheads.

---

## 1. Distributed Tracing

A single request in a microservices system may touch 10–50 services. When it's slow or fails, you need to know **exactly where** time was spent. Distributed tracing instruments this by propagating a trace context through the request chain.

### W3C Trace Context Standard (RFC)

Every HTTP request carries:
```
traceparent: 00-{trace-id}-{parent-span-id}-{flags}

Example:
traceparent: 00-4bf92f3577b34da6a3ce929d0e0e4736-00f067aa0ba902b7-01
              │  │                              │                │
              │  trace-id (128-bit hex)         span-id (64-bit) │
              version                                        flags (sampled)
```

The `trace-id` is constant for the entire request chain. Each service creates a new `span` with its own `span-id` and sets `parent-span-id` to the span it received. All spans are reported to a trace collector (Jaeger, Zipkin, Tempo, AWS X-Ray).

### Reading a Trace

```
Trace ID: 4bf92f3577b34da6a3ce929d0e0e4736

[0ms]  API Gateway (100ms total)
  [2ms]  Auth Service (5ms)
  [8ms]  User Service (20ms)
    [10ms] DB Query (15ms)   ← 75% of User Service time
  [30ms] Product Service (60ms) ← 60% of total request time
    [30ms] Cache hit (2ms)
    [33ms] DB Query (55ms) ← HOT SPOT
  [92ms] Response Assembly (8ms)

Total: 100ms (P99)
Root cause: Product Service DB query is 55ms — 55% of total latency.
```

### Causal Debugging with Traces

Traces are not just performance tools — they enable **causal debugging**:

```
Scenario: "user reported receiving someone else's order confirmation"

Steps:
1. Find the trace for the user's order (trace_id from their session log)
2. Walk the trace: API → Order Service → User Service → Notification Service
3. At Notification Service: "fetch user email for order" → used wrong user_id
4. Walk back to Order Service span: passed user_id from request context, not from order record
5. Order record user_id: NULL (order was created with a bug that set user_id=NULL)
6. Fallback: Notification Service used session user_id as default

The trace makes the entire causal chain visible in one view.
```

---

## 2. Tail Latency Deep Dive

### Why P99 Matters More Than P50

```
Latency percentiles for a typical web service:
  P50:  10ms   ← "median" — half of requests are faster
  P75:  25ms
  P90:  60ms
  P95:  120ms
  P99:  350ms  ← 1 in 100 requests is at least this slow
  P999: 1200ms ← 1 in 1000

For a service with 100 downstream calls:
  P(any call > 350ms) ≈ 1 - (1-0.01)^100 = 1 - 0.366 = 63%
  → 63% of "top-level requests" experience > 350ms in at least one downstream call
```

P99 and P999 are what real users experience, especially in fan-out architectures.

### Sources of Tail Latency

**GC pauses**: Java/Go GC can pause all application threads for 50ms–2 seconds. During a GC pause, all in-flight requests wait. The paused requests all complete "late" simultaneously, creating a periodic P99 spike that correlates with GC frequency.

```
GC Timeline:
  Normal:  10ms, 10ms, 11ms, 9ms, 10ms, 10ms
  GC runs: 10ms, 10ms, 10ms, [300ms GC pause] → all requests in flight get +300ms
  Result:  P99 spike every GC cycle
```

**Head-of-line blocking**: a slow operation blocks a worker thread/goroutine, delaying all subsequent requests waiting for that worker.

**Noisy neighbor**: another VM or container on the same physical host saturates CPU/disk/network, starving your process.

**Queue buildup**: when arrival rate exceeds service rate momentarily, requests queue. The queue drains slowly, causing latency spikes for all requests that arrived during the buildup.

### Hedged Requests

One approach to reducing tail latency: **hedging**. Send the same request to N replicas; use the first response; cancel the rest.

```
Client sends request to Replica A.
After 50ms (95th percentile latency), if no response yet:
  Client also sends to Replica B.
  Whichever responds first → use that; cancel the other.

Cost: ~5% extra load (only 5% of requests trigger the hedge)
Benefit: P99 is bounded by P50 of the max(A,B) which is much lower than P99 of A alone
```

Google uses hedging in Bigtable client libraries. The key parameter: "hedging delay" (when to issue the second request). Set it at P95 of normal latency.

---

## 3. Metastable Failures

A **metastable failure** is a system state where:
1. An initial trigger causes degradation
2. The degradation triggers feedback mechanisms (retries, circuit breakers opening partially, timeouts) that maintain the degraded state
3. Even after the initial trigger is removed, the system stays degraded

```
Trigger: DNS resolver becomes slow (50ms instead of 5ms)
  │
  ▼
Application connections time out waiting for DNS
  │
  ▼
Applications retry DNS queries (backoff + retry = 2x the DNS load)
  │
  ▼
DNS resolvers are now overloaded by retry storms
  │
  ▼
DNS responses become even slower → more timeouts → more retries
  │
  ▼
Trigger is removed (bad config rolled back): DNS would be fast now,
but the retry storm continues because clients are in exponential backoff
with jitter spread over minutes.
```

This is what happened in the AWS December 2021 incident. The fix required: 
1. Identifying the feedback loop (retries amplifying load)
2. Temporarily throttling retry rates across all clients (breaking the loop)
3. Gradually restoring capacity

### Detecting Metastability

Signs:
- Error rate / latency that **doesn't improve** after the apparent root cause is fixed
- Throughput that's significantly lower than the system's known capacity
- Retry counters that are high and growing even when success rates are improving
- CPU/memory at high utilization despite low request rate

### Breaking the Loop

```
Strategies:
1. Reduce load: shed traffic (drop lowest-priority requests)
2. Break feedback: add jitter to retries, enforce exponential backoff caps
3. Isolate: take the struggling component out of rotation, let it drain
4. Shed: circuit breaker open → stop retrying altogether → component recovers
5. Restart: sometimes the only way out is a full restart of the affected service
```

---

## 4. Cascading Failures

A **cascading failure** is when the failure of one component causes failures in dependent components, which cause further failures, until the entire system is down.

```
Normal load:
  Frontend → Service A (5% CPU)
           → Service B (20% CPU)
           → Service C (60% CPU)

Service C fails:
  Service B: requests to C time out (slow fail) → threads block → thread pool exhausted
  Service B now fails (unavailable, thread pool full)

Service A: requests to B time out → same pattern
  Service A fails

Frontend: requests fail → user sees 500s across all endpoints
(even endpoints that don't use C)
```

The cascade happens because each layer exhausts its resources waiting for the failing downstream rather than failing fast.

### Prevention Mechanisms

**Circuit Breaker** (Module 06 reference): tracks failure rate; when above threshold, "opens" and returns errors immediately without calling downstream. Gives the downstream time to recover without accepting more load.

```
State:    CLOSED → (failure rate > 50%) → OPEN → (after timeout) → HALF_OPEN → CLOSED
  CLOSED:    pass all requests through
  OPEN:      fail fast (don't call downstream)
  HALF_OPEN: allow 1 test request; if succeeds → CLOSED; if fails → OPEN again
```

**Bulkheads**: isolate resources per downstream. Each service gets its own thread pool, connection pool, or quota:

```
Without bulkhead:
  Shared thread pool: 100 threads
  Service C is slow → takes 100 threads → Service B and other services starve

With bulkhead:
  Service C pool: 30 threads
  Service B pool: 30 threads
  Other pool: 40 threads
  Service C slow → 30 threads used by C, but 70 remain for everything else
```

Bulkheads named after the compartments in a ship's hull that prevent flooding in one compartment from sinking the ship.

**Timeout hierarchy**: every downstream call must have a timeout that is **shorter than the caller's timeout**:

```
Client timeout: 2000ms
  API Gateway timeout: 1800ms
    Service A timeout to Service B: 1500ms
      Service B timeout to DB: 1200ms
```

This ensures that by the time the client gives up, all in-flight requests have already timed out and released their resources. If timeouts are not hierarchically shorter, resources leak upstream.

---

## 5. Load Shedding and Backpressure

### Load Shedding

When a service is overloaded, it must actively **drop** some requests to protect itself and prevent cascade:

```python
class AdaptiveLoadShedder:
    def should_accept(self, request):
        current_inflight = self.semaphore.current_count()
        if current_inflight > self.max_inflight:
            # Shed based on priority
            if request.priority == "CRITICAL":
                return True  # always accept critical
            elif current_inflight > self.max_inflight * 1.5:
                return False  # hard limit: shed all non-critical
            else:
                # probabilistic shedding based on load
                excess_ratio = current_inflight / self.max_inflight
                return random.random() > (excess_ratio - 1.0)
        return True
```

Strategies:
- **Static limit**: reject when concurrency > N (simplest)
- **Priority-based**: critical > best-effort > background
- **LIFO queue shedding**: drop newest requests (they haven't been waiting as long, so user timeout is less likely; keeping old requests prevents them from becoming wasted work)
- **P99 latency target**: use a gradient descent approach (Netflix's Concurrency Limit library) to auto-tune the concurrency limit

### Backpressure

**Backpressure** is the mechanism by which a slow consumer signals a producer to slow down:

```
Producer   ─── 10,000 msg/s ───►  Consumer (can process 1,000 msg/s)
               queue fills up ↑
               Producer must slow down

Pull model:  Consumer requests N messages at a time → natural backpressure
Push model:  Producer must monitor queue depth and throttle when queue fills

Reactive Streams spec (used by Project Reactor, Akka Streams):
  Subscriber.request(n) → "I can handle n more items"
  Publisher.onNext(item) → only called after subscriber requests it
```

Kafka implements backpressure via partition lag: the consumer reads at its own pace; the producer does not throttle. If the consumer is too slow, the lag grows. The consumer's backpressure signal is in monitoring (alert on lag > threshold), not in the protocol itself.

Flink implements backpressure natively: a slow operator causes its input buffers to fill, which causes the upstream operator's output buffers to fill, eventually reaching the source which throttles its read rate from Kafka.

---

## Debugging Recipes

**1. Start with distributed traces, not logs.** Logs tell you what happened on one node. Traces tell you the causal chain across all nodes. For any latency or correctness issue spanning multiple services, traces are always the right starting point.

**2. For tail latency, correlate with GC pauses.** If P99 spikes are periodic and correlated with GC intervals (JVM `-Xloggc`, Go's `GODEBUG=gctrace=1`), tune GC or switch to a GC-free language for latency-sensitive paths.

**3. For metastable failures, check retry amplification.** Run `sum(retry_count) / sum(request_count)` over a 5-minute window. If this ratio is > 2, there's a retry storm. Enforce exponential backoff + jitter and add retry budgets.

**4. For cascading failures, check thread pool exhaustion.** Look for metrics like `executor.queue.size`, `http.connections.active`, or `semaphore.current_count` near their limits. Add Hystrix/Resilience4J circuit breakers to downstream calls.

**5. Use flamegraphs for CPU-bound latency.** When a service is slow but traces show the latency is "inside" a single service (not waiting for downstream), use `perf` (Linux), `async-profiler` (JVM), or `pprof` (Go) to generate a flamegraph. The wide bar at the top is your bottleneck.

---

## Checkpoint

**Q1.** A service has P99 latency of 200ms. It makes 20 independent downstream calls. What is the approximate probability that any one call exceeds 200ms, and how does the aggregate P99 compare?

**A1.** P(one call > 200ms) = 0.01 (by definition of P99). P(at least one of 20 calls > 200ms) = 1 - 0.99^20 ≈ 1 - 0.818 = 18.2%. So roughly 18% of top-level requests experience > 200ms on at least one call. The aggregate P99 is dominated by the maximum of 20 calls, not the average.

**Q2.** Explain the feedback loop that makes a metastable failure self-sustaining. What is the key mechanism that keeps the system in the bad state after the original trigger is gone?

**A2.** The feedback loop: (1) a trigger causes increased failure rate, (2) clients retry, (3) retries add more load to an already-stressed system, (4) the increased load causes more failures, (5) repeat. The key mechanism is **retries amplifying load** — each client retry adds to the system's total load, maintaining or increasing the overload even after the original trigger is removed. The system stays stressed because clients are still retrying at high rates.

**Q3.** What is the timeout hierarchy rule, and why is it important for preventing resource leaks during cascading failures?

**A3.** Each service's timeout for downstream calls must be shorter than the timeout its own callers have for it (e.g., Client: 2s, Gateway: 1.8s, Service A to B: 1.5s). Without this, a slow Service B causes Service A's threads to block for 2s (client timeout), even though B's requests haven't timed out yet. These threads hold connections, memory, and locks — the resource leak that causes cascading failure. With the hierarchy, B's requests time out first, freeing resources before the caller gives up.

**Q4.** What is the difference between load shedding and backpressure?

**A4.** Load shedding is **dropping requests** at the entry point when the system is overloaded — it's proactive rejection to protect the service. Backpressure is **signaling to producers** to slow their production rate when the consumer can't keep up — it's upstream throttling to prevent queue buildup. Load shedding works when you can't stop the producer (e.g., user HTTP requests). Backpressure works when you control the producer (e.g., Flink operator slowing its upstream, Reactive Streams).

**Q5.** What does a circuit breaker's HALF_OPEN state do, and why is it necessary?

**A5.** HALF_OPEN allows one test request through after the OPEN timeout expires. If the test request succeeds, the circuit transitions to CLOSED (downstream recovered). If it fails, back to OPEN (not yet recovered). It is necessary because the OPEN state blocks all requests — if the downstream recovers, the circuit would stay OPEN forever without a probe mechanism. HALF_OPEN is the probe that detects recovery without flooding a recovering system.

**Q6.** A service's flamegraph shows 70% of CPU time spent in `JSON.unmarshal()`. Is this a distributed systems problem or a local problem? What would you do?

**A6.** This is a local problem (not distributed), but it manifests as high latency and timeout-induced cascades. The fix: switch to a faster serialization format (Protocol Buffers: 3–10× faster than JSON for large objects), use a streaming JSON parser for large payloads, or add field-level caching to avoid re-parsing the same objects. The distributed tracing would show the latency is "inside" this service's span, narrowing the scope to this local CPU bottleneck.

---

You have completed all 10 modules of Course 39 — Distributed Systems Fundamentals. You now have the theoretical foundation for every distributed systems interview question and production debugging scenario at a Tier-1 company. The 12 challenges ahead will force you to implement these concepts — the gap between understanding them and coding them correctly is exactly where most SDE-2 interviews break candidates.
