# Circuit Breaker Sanity

Uber's payment service routes thousands of requests per second through a chain of downstream providers. When one provider starts responding slowly — 2 seconds instead of 50 ms — every Tomcat thread that calls it blocks for 2 full seconds. With a default thread pool of 200 threads and 100 requests per second arriving, all 200 threads are blocked within 2 seconds, and new requests queue until they time out. The result is total service unavailability even though only one dependency is degraded.

## The incident

`DownstreamClient.callDownstream()` sleeps for 2 seconds on 60% of calls and throws `RuntimeException` to simulate a flaky provider. With no circuit breaker, the endpoint `GET /pay` blocks Tomcat threads proportional to the percentage of slow calls × request rate × response time. The service becomes unresponsive — not because of CPU or memory, but because of thread exhaustion.

## Context

`setup.sh` plants a Spring Boot project:

```
~/.kube-dojo-work/course-41/04-circuit-breaker-sane/
├── pom.xml                              # includes resilience4j-spring-boot3
└── src/
    ├── main/java/com/dojo/cb/
    │   ├── CbApplication.java
    │   ├── DownstreamClient.java        ← flaky downstream (do not modify)
    │   └── PaymentController.java      ← add @CircuitBreaker + @Bulkhead here
    └── resources/
        └── application.yml             ← fill in Resilience4j config here
```

`DownstreamClient.callDownstream()` is intentionally not modifiable — it represents a third-party dependency you cannot control.

## Mission

Add Resilience4j circuit breaker and semaphore bulkhead to `PaymentController.pay()`:

1. Add `@CircuitBreaker(name = "downstream", fallbackMethod = "payFallback")` to `pay()`.
2. Add `@Bulkhead(name = "downstream", type = Bulkhead.Type.SEMAPHORE)` to `pay()`.
3. Add a `payFallback(Exception e)` method returning `ResponseEntity<String>` with HTTP 503.
4. Configure `resilience4j` in `application.yml` with reasonable values.

The verifier fires 20 concurrent requests. It asserts:

| Assertion | Requirement |
|-----------|-------------|
| Fast-fail count | At least 15 of 20 requests complete in under 3 seconds |
| Response codes | Each response is 200 (success) or 503 (fast-fail) — not an exception |
| Post-storm health | 1 additional request after the storm returns 200 or 503 within 2 seconds |

Without circuit breaker + bulkhead, most of the 20 requests will block for 2+ seconds each before eventually failing — the test times out waiting.

## Suggested `application.yml` values

```yaml
resilience4j:
  circuitbreaker:
    instances:
      downstream:
        slidingWindowSize: 10
        failureRateThreshold: 50
        waitDurationInOpenState: 10s
        permittedNumberOfCallsInHalfOpenState: 3
  bulkhead:
    instances:
      downstream:
        maxConcurrentCalls: 5
        maxWaitDuration: 100ms
```

## Understanding the state machine

```
         failureRate > threshold
CLOSED ──────────────────────────► OPEN
  ▲                                  │
  │   success > permitted calls      │  waitDurationInOpenState expires
  └────────────────────────── HALF_OPEN ◄───────────────────────────────┘
```

- **CLOSED:** calls pass through normally; failures are counted.
- **OPEN:** calls fail immediately with `CallNotPermittedException` → hits fallback → 503. No actual call to downstream.
- **HALF_OPEN:** permits `permittedNumberOfCallsInHalfOpenState` test calls to check if downstream recovered. If they succeed, moves to CLOSED. If they fail, back to OPEN.

The bulkhead limits concurrent calls to `maxConcurrentCalls`. When exceeded, `BulkheadFullException` is thrown → hits fallback → 503. This is the primary defense against thread exhaustion on slow calls.

## Debugging

**Symptom:** `@CircuitBreaker` annotation has no effect.
**Cause:** `spring-boot-starter-aop` is not in `pom.xml`, or the controller is not Spring-managed, or Resilience4j auto-config is disabled.
**Fix:** Confirm `spring-boot-starter-aop` is a dependency. Check `@SpringBootApplication` is on `CbApplication`.

**Symptom:** Fallback method not found.
**Cause:** Fallback signature must match — same return type, same parameters, plus one `Exception` or specific exception type as the last parameter.
**Fix:** `public ResponseEntity<String> payFallback(Exception e)` — exact return type and exception parameter.

**Symptom:** Bulkhead has no effect — all 20 requests block.
**Cause:** `Bulkhead.Type.THREADPOOL` was used instead of `SEMAPHORE`. Thread pool bulkhead uses separate threads; semaphore bulkhead counts concurrent callers.
**Fix:** Use `type = Bulkhead.Type.SEMAPHORE` explicitly.

## Verify

```bash
bash courses/course-41-java-spring-boot/challenges/04-circuit-breaker-sane/verify.sh
```
