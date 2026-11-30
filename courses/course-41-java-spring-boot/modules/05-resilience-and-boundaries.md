# Resilience and Service Boundaries

Uber's payment service uses circuit breakers to prevent a slow payment provider from cascading into ride request failures. Without explicit boundaries, a 2-second timeout on one dependency holds all 200 Tomcat threads, starving every other endpoint and turning a partial outage into a full-service blackout. Resilience4j gives Spring Boot a composable fault-tolerance toolkit — circuit breaker, bulkhead, retry, rate limiter, and time limiter — that you layer declaratively via annotations.

---

## 1. Circuit Breaker — the state machine

A circuit breaker wraps a call and trips open when the failure rate exceeds a threshold, short-circuiting calls fast rather than waiting for timeouts.

```
 CLOSED ──(failure rate > threshold)──▶ OPEN
   ▲                                      │
   │                                      ▼
   └──(probe calls succeed)── HALF_OPEN ◀─┘
                                (after waitDuration)
```

States:
- **CLOSED**: normal operation, calls pass through, sliding window tracks outcomes.
- **OPEN**: calls are rejected immediately with `CallNotPermittedException`; fallback executes.
- **HALF_OPEN**: `permittedNumberOfCallsInHalfOpenState` probe calls are made; if they succeed, transitions to CLOSED; if they fail, back to OPEN.

Add the dependency:

```xml
<dependency>
  <groupId>io.github.resilience4j</groupId>
  <artifactId>resilience4j-spring-boot3</artifactId>
</dependency>
<dependency>
  <groupId>org.springframework.boot</groupId>
  <artifactId>spring-boot-starter-aop</artifactId>
</dependency>
```

Configuration in `application.yml`:

```yaml
resilience4j:
  circuitbreaker:
    instances:
      paymentService:
        slidingWindowType: COUNT_BASED
        slidingWindowSize: 20
        failureRateThreshold: 50
        waitDurationInOpenState: 15s
        permittedNumberOfCallsInHalfOpenState: 5
        recordExceptions:
          - java.io.IOException
          - java.util.concurrent.TimeoutException
        ignoreExceptions:
          - com.example.payment.PaymentDeclinedException
  retry:
    instances:
      paymentService:
        maxAttempts: 3
        waitDuration: 300ms
        enableExponentialBackoff: true
        exponentialBackoffMultiplier: 2
        enableRandomizedWait: true
        randomizedWaitFactor: 0.3
        retryExceptions:
          - java.io.IOException
        ignoreExceptions:
          - com.example.payment.PaymentDeclinedException
```

---

## 2. Complete PaymentClient with Circuit Breaker + Retry + Fallback

```java
package com.example.payment;

import io.github.resilience4j.circuitbreaker.annotation.CircuitBreaker;
import io.github.resilience4j.retry.annotation.Retry;
import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.client.RestClient;

@Service
public class PaymentClient {

    private static final Logger log = LoggerFactory.getLogger(PaymentClient.class);
    private final RestClient restClient;

    public PaymentClient(RestClient.Builder builder) {
        this.restClient = builder
                .baseUrl("https://payment-provider.internal")
                .build();
    }

    @CircuitBreaker(name = "paymentService", fallbackMethod = "chargeCardFallback")
    @Retry(name = "paymentService")
    public PaymentResult chargeCard(ChargeRequest request) {
        return restClient.post()
                .uri("/v2/charge")
                .body(request)
                .retrieve()
                .body(PaymentResult.class);
    }

    // Fallback is called when CB is OPEN or all retries are exhausted.
    // Signature must match the annotated method plus a Throwable parameter.
    private PaymentResult chargeCardFallback(ChargeRequest request, Throwable cause) {
        log.warn("Payment provider unavailable ({}), returning PENDING for orderId={}",
                cause.getClass().getSimpleName(), request.orderId());
        // SAP context: write to outbox table for eventual consistency
        return PaymentResult.pending(request.orderId());
    }
}
```

Key rules:
- Fallback method must be in the **same class** (AOP proxy requirement).
- Fallback signature = original params + `Throwable` at end.
- Annotate `@Retry` **inside** `@CircuitBreaker` (retry fires first, CB observes the final outcome).
- `PaymentDeclinedException` is listed in `ignoreExceptions` — a declined card is not a provider failure and must not count toward the failure rate.

---

## 3. Bulkhead — isolation, not just limiting

Bulkheads prevent one slow dependency from starving all threads. Resilience4j offers two types:

**SemaphoreBulkhead** (default): limits concurrent calls via a counting semaphore. Lightweight. Calls share the caller's thread. Use when downstream is fast but you need concurrency capping.

**ThreadPoolBulkhead**: runs calls on a dedicated thread pool. Caller thread is freed immediately. Use when downstream can be slow and you need the caller thread back.

```java
@Service
public class ReportingClient {

    private final RestClient restClient;

    public ReportingClient(RestClient.Builder builder) {
        this.restClient = builder.baseUrl("https://slow-reporting-service.internal").build();
    }

    // ThreadPool bulkhead: reporting calls get their own pool, never touching Tomcat threads
    @Bulkhead(name = "reportingService", type = Bulkhead.Type.THREADPOOL)
    public CompletableFuture<Report> fetchReport(String reportId) {
        Report report = restClient.get()
                .uri("/reports/{id}", reportId)
                .retrieve()
                .body(Report.class);
        return CompletableFuture.completedFuture(report);
    }
}
```

```yaml
resilience4j:
  thread-pool-bulkhead:
    instances:
      reportingService:
        maxThreadPoolSize: 10
        coreThreadPoolSize: 5
        queueCapacity: 20
        keepAliveDuration: 20ms
```

When the queue fills (`BulkheadFullException`), the call is rejected immediately — better than queuing indefinitely.

---

## 4. Rate Limiter

A rate limiter protects a downstream service you are calling, ensuring you don't overwhelm it even under a traffic spike.

```yaml
resilience4j:
  ratelimiter:
    instances:
      externalApi:
        limitForPeriod: 100
        limitRefreshPeriod: 1s
        timeoutDuration: 100ms
```

```java
@RateLimiter(name = "externalApi", fallbackMethod = "rateLimitFallback")
public ExternalData callExternalApi(String key) {
    return externalRestClient.get().uri("/data/{key}", key).retrieve().body(ExternalData.class);
}

private ExternalData rateLimitFallback(String key, RequestNotPermitted ex) {
    log.warn("Rate limit hit for key={}", key);
    return ExternalData.empty();
}
```

`timeoutDuration` is how long the caller blocks waiting for a permit before getting `RequestNotPermitted`. Set it low (100ms) so callers don't pile up.

---

## 5. TimeLimiter for Async Calls

`@TimeLimiter` works with `CompletableFuture` or reactive types. It races the future against a timeout and cancels if the timeout fires first.

```yaml
resilience4j:
  timelimiter:
    instances:
      slowService:
        timeoutDuration: 2s
        cancelRunningFuture: true
```

```java
@CircuitBreaker(name = "slowService", fallbackMethod = "slowFallback")
@TimeLimiter(name = "slowService")
public CompletableFuture<SlowResult> callSlowService(String id) {
    return CompletableFuture.supplyAsync(() ->
        slowRestClient.get().uri("/compute/{id}", id).retrieve().body(SlowResult.class)
    );
}

private CompletableFuture<SlowResult> slowFallback(String id, TimeoutException ex) {
    return CompletableFuture.completedFuture(SlowResult.timeout(id));
}
```

Exception hierarchy: `TimeoutException` (TimeLimiter), `BulkheadFullException` (Bulkhead), `CallNotPermittedException` (CircuitBreaker), `RequestNotPermitted` (RateLimiter). Log these differently — a `CallNotPermittedException` means the CB is already open (downstream is degraded); a `TimeoutException` means the downstream is responding but slowly.

---

## 6. Hedged Requests with WebFlux

Hedging fires two requests and takes the first response, discarding the second. Useful for p99 tail-latency reduction on idempotent reads.

```java
@Service
public class HedgedSearchClient {

    private final WebClient webClient;

    public HedgedSearchClient(WebClient.Builder builder) {
        this.webClient = builder.baseUrl("https://search.internal").build();
    }

    public Mono<SearchResult> search(String query) {
        Mono<SearchResult> primary = fetchSearch(query);
        // Hedge fires 50ms after the primary. If primary completes first, hedge is cancelled.
        Mono<SearchResult> hedge = fetchSearch(query).delaySubscription(Duration.ofMillis(50));
        return Mono.firstWithValue(primary, hedge)
                .timeout(Duration.ofSeconds(2))
                .onErrorReturn(SearchResult.empty());
    }

    private Mono<SearchResult> fetchSearch(String query) {
        return webClient.get()
                .uri("/search?q={q}", query)
                .retrieve()
                .bodyToMono(SearchResult.class);
    }
}
```

Hedging is only valid for **idempotent** operations (GET, or POSTs with idempotency keys). Never hedge a payment or write.

---

## 7. Graceful Shutdown

Spring Boot's graceful shutdown lets in-flight requests complete before the process exits.

```yaml
server:
  shutdown: graceful
spring:
  lifecycle:
    timeout-per-shutdown-phase: 30s
```

Shutdown sequence with Kubernetes:
1. Pod receives `SIGTERM` from K8s.
2. Spring sets readiness to `DOWN` (Actuator `/actuator/health/readiness` returns 503).
3. Load balancer (kube-proxy) stops routing new traffic (takes ~5s due to endpoint propagation).
4. Spring waits for in-flight requests (up to 30s).
5. `SmartLifecycle` beans stop in reverse phase order.
6. Process exits.

For background work queues, implement `SmartLifecycle`:

```java
package com.example.lifecycle;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.context.SmartLifecycle;
import org.springframework.stereotype.Component;

import java.util.concurrent.BlockingQueue;
import java.util.concurrent.LinkedBlockingQueue;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicBoolean;

@Component
public class WorkQueueLifecycle implements SmartLifecycle {

    private static final Logger log = LoggerFactory.getLogger(WorkQueueLifecycle.class);
    private final BlockingQueue<Runnable> workQueue = new LinkedBlockingQueue<>(1000);
    private final AtomicBoolean running = new AtomicBoolean(false);

    @Override
    public void start() {
        running.set(true);
        log.info("WorkQueue lifecycle started");
    }

    @Override
    public void stop(Runnable callback) {
        log.info("Draining work queue ({} items remaining)...", workQueue.size());
        // Process remaining items before signalling completion
        try {
            Runnable task;
            long deadline = System.currentTimeMillis() + 25_000; // 25s drain budget
            while ((task = workQueue.poll(1, TimeUnit.SECONDS)) != null
                    && System.currentTimeMillis() < deadline) {
                try {
                    task.run();
                } catch (Exception e) {
                    log.error("Task failed during drain", e);
                }
            }
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
        } finally {
            running.set(false);
            log.info("Work queue drained");
            callback.run(); // signal Spring that this lifecycle bean has stopped
        }
    }

    @Override
    public boolean isRunning() {
        return running.get();
    }

    @Override
    public int getPhase() {
        // Higher phase = stops earlier. Default HTTP connector phase is Integer.MAX_VALUE - 1.
        // We want to stop after HTTP stops accepting requests.
        return Integer.MAX_VALUE - 2;
    }

    public void submit(Runnable task) {
        if (!running.get()) {
            throw new IllegalStateException("WorkQueue is shutting down");
        }
        workQueue.offer(task);
    }
}
```

---

## 8. Readiness vs Liveness

| Probe | Question | Failure action | Example indicator |
|-------|----------|----------------|-------------------|
| `liveness` | Is the JVM healthy? Should K8s restart? | Pod restart | Deadlock detected, OOM, infinite loop |
| `readiness` | Should this pod receive traffic? | Remove from load balancer | DB connection lost, warming up |
| `startup` | Has the app finished starting? | Delay liveness checks | Slow schema migration on boot |

Configure in Actuator:
```yaml
management:
  endpoint:
    health:
      probes:
        enabled: true
  health:
    livenessState:
      enabled: true
    readinessState:
      enabled: true
```

Custom readiness indicator:
```java
@Component
public class DatabaseReadinessIndicator implements HealthIndicator {

    private final DataSource dataSource;

    public DatabaseReadinessIndicator(DataSource dataSource) {
        this.dataSource = dataSource;
    }

    @Override
    public Health health() {
        try (var conn = dataSource.getConnection()) {
            conn.isValid(1); // 1-second probe timeout
            return Health.up().build();
        } catch (Exception e) {
            // readiness goes DOWN — K8s removes pod from Service endpoints
            return Health.down(e).build();
        }
    }
}
```

---

## Debugging

| Symptom | Cause | Fix |
|---------|-------|-----|
| CB stuck in OPEN, never recovers | `waitDurationInOpenState` too long OR probe calls also failing | Check `permittedNumberOfCallsInHalfOpenState` probes — if downstream is still down they re-open. Reduce `waitDurationInOpenState` for faster recovery |
| `BulkheadFullException` immediately on start | Queue too small relative to burst | Increase `queueCapacity` or switch from Semaphore to ThreadPool bulkhead with larger pool |
| Retry storm amplifies failures | All callers retry simultaneously on a shared downstream | Add `enableRandomizedWait: true` with `randomizedWaitFactor: 0.5` to spread retries |
| `@Retry` not retrying — zero retries logged | `retryExceptions` not matching actual exception class | Check exception inheritance — if service throws `WrappedException` wrapping `IOException`, add the wrapper or use `retryOnResult` predicate |
| Graceful shutdown ignores in-flight requests | `server.shutdown=graceful` not set, or `timeout-per-shutdown-phase` too short | Set both. Add `preStop: exec: command: ["sleep", "5"]` in K8s pod spec to let endpoint propagation complete before SIGTERM |
| Liveness probe killing healthy pods | Liveness check too aggressive — startup takes longer than `initialDelaySeconds` | Add `startupProbe` with `failureThreshold: 30` and `periodSeconds: 10` (300s budget). Liveness only starts after startup succeeds |

---

## Checkpoint

1. **A circuit breaker transitions OPEN → HALF_OPEN after what condition?**
   After `waitDurationInOpenState` elapses; it allows `permittedNumberOfCallsInHalfOpenState` probe calls through.

2. **What exception is thrown when a circuit breaker is OPEN?**
   `io.github.resilience4j.circuitbreaker.CallNotPermittedException`.

3. **Why must fallback method be in the same class as the annotated method?**
   Spring AOP creates a proxy; the proxy intercepts the outer call. A fallback in a different class would not be reachable through the proxy's AOP interception chain.

4. **ThreadPoolBulkhead vs SemaphoreBulkhead — when does ThreadPool win?**
   When the downstream call is slow (seconds). ThreadPool frees the caller thread immediately; Semaphore ties up the caller thread for the duration of the call.

5. **Why should retried operations be idempotent?**
   On network timeout, the server may have already processed the request. A non-idempotent retry (e.g., charging a card twice) causes duplicate side effects. Use idempotency keys on upstream calls.

6. **What is the correct annotation order when combining `@CircuitBreaker` and `@Retry`?**
   `@CircuitBreaker` on the outer layer, `@Retry` on the inner. Retry fires first; the CB observes the **final** outcome (all retries exhausted = one failure counted).

7. **What does `server.shutdown=graceful` NOT do by itself in Kubernetes?**
   It does not prevent new traffic from arriving during the gap between SIGTERM and endpoint propagation. Add `preStop: sleep 5` in pod spec to let kube-proxy remove the pod from endpoints before the JVM starts shutting down.

8. **Readiness goes DOWN during a long DB migration. What is the K8s effect?**
   The pod is removed from the Service's endpoint slice. Existing connections to the pod are not terminated; in-flight requests continue. No restart occurs. When readiness returns UP, the pod re-enters the endpoint slice.
