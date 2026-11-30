# Solution — Circuit Breaker Sanity

## Step 1: Update `PaymentController.java`

```java
package com.dojo.cb;

import io.github.resilience4j.bulkhead.annotation.Bulkhead;
import io.github.resilience4j.circuitbreaker.annotation.CircuitBreaker;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

@RestController
public class PaymentController {

    @Autowired
    private DownstreamClient downstreamClient;

    @GetMapping("/pay")
    @CircuitBreaker(name = "downstream", fallbackMethod = "payFallback")
    @Bulkhead(name = "downstream", type = Bulkhead.Type.SEMAPHORE)
    public ResponseEntity<String> pay() {
        String result = downstreamClient.callDownstream();
        return ResponseEntity.ok("Payment processed: " + result);
    }

    public ResponseEntity<String> payFallback(Exception e) {
        return ResponseEntity.status(HttpStatus.SERVICE_UNAVAILABLE)
                             .body("Service temporarily unavailable: " + e.getMessage());
    }
}
```

## Step 2: `application.yml` configuration

The `setup.sh` already adds suggested values. If you removed them, add them back:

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

## Why each part is required

**`@CircuitBreaker`**: after `failureRateThreshold` (50%) of the last `slidingWindowSize` (10) calls fail, the circuit opens. All subsequent calls immediately throw `CallNotPermittedException` → hits `payFallback` → 503 response in < 1ms. The circuit stays open for `waitDurationInOpenState` (10s), then half-opens to test recovery.

**`@Bulkhead(type = SEMAPHORE)`**: limits concurrent callers to `maxConcurrentCalls` (5). Thread 6 arrives while 5 are blocked in the 2-second downstream call — it waits at most `maxWaitDuration` (100ms) then gets `BulkheadFullException` → hits `payFallback` → 503. This prevents all 20 concurrent requests from blocking simultaneously.

**`payFallback(Exception e)`**: the fallback method signature must exactly match the guarded method signature, plus an additional `Exception` (or specific subtype) as the last parameter. The return type must be identical. Getting the signature wrong causes the annotation processor to silently ignore the fallback, and unhandled exceptions become 500 responses.

**Annotation order**: `@CircuitBreaker` wraps `@Bulkhead` wraps the actual call. If the bulkhead is full, `BulkheadFullException` is thrown — the circuit breaker sees this as a failure and counts it toward its sliding window. This can cause the circuit to open faster than the failure rate alone would suggest, which is the correct behavior: bulkhead overflow is a symptom of a degraded downstream.

## State machine walkthrough (20 concurrent requests)

1. Requests 1–5 enter the bulkhead (all 5 slots occupied), begin 2-second blocking calls.
2. Requests 6–20 arrive: bulkhead is full → `BulkheadFullException` → `payFallback` → 503 immediately.
3. After 10 calls complete (some succeed, most fail), `failureRateThreshold` trips → circuit opens.
4. Remaining requests: `CallNotPermittedException` → `payFallback` → 503 immediately.
5. Result: requests 6–20 all complete in < 200ms. The 5 that blocked the bulkhead resolve after 2s each. 15+ requests completed fast.
