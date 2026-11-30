# WebFlux Backpressure

Monzo processes roughly 100,000 concurrent WebSocket connections for push notifications. At that scale, a producer that emits faster than a consumer can process — with no demand signalling — will buffer unboundedly until the JVM throws `OutOfMemoryError`. This is the classic backpressure failure mode in reactive systems.

## The incident

A new event-streaming endpoint in the transaction feed service was returning `Flux<String>` backed by `Flux.range(1, 10_000)`. In testing it looked fine. Under load with slow mobile clients (poor network, 50 ms per element), the in-process buffer grew to tens of millions of elements before the GC gave up.

## Context

`setup.sh` plants a Spring Boot WebFlux project:

```
~/.kube-dojo-work/course-41/02-webflux-backpressure/
├── pom.xml
└── src/
    ├── main/java/com/dojo/stream/
    │   ├── StreamApplication.java
    │   └── EventController.java      ← the endpoint you fix
    └── test/java/com/dojo/stream/
        └── SampleTest.java           ← visible sanity test
```

The broken endpoint in `EventController.java`:

```java
@GetMapping(value = "/events", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
public Flux<String> events() {
    return Flux.range(1, 10_000).map(i -> "event-" + i);
    // No demand control — emits all 10,000 regardless of subscriber readiness
}
```

## Mission

Modify `EventController.events()` so a demand-limited subscriber receives elements in bounded batches rather than receiving all 10,000 at once.

The verifier does the following:

1. Instantiates `EventController` directly (no network).
2. Calls `events()` and subscribes with a `BaseSubscriber` that only ever requests **50** elements.
3. After requesting 50, it asserts that the total number of items produced and queued upstream does not exceed **100** (i.e. the prefetch window is bounded).
4. Verifies that `take(100).collectList().block()` completes successfully and returns exactly 100 items.

If you use `limitRate(100)` the verifier passes. If you use `onBackpressureBuffer(500)` the verifier also passes. Without any backpressure control the upstream emits all 10,000 regardless of demand, and the hidden test asserts the bounded-production constraint fails.

## Prerequisites

```bash
cd ~/.kube-dojo-work/course-41/02-webflux-backpressure
mvn -q dependency:go-offline
```

## Why backpressure matters

In Reactive Streams, **demand** flows upstream and **data** flows downstream. A `Subscription.request(n)` call is the subscriber telling the publisher "I can handle n more elements right now." Without `limitRate`, `Flux.range` emits all items into the internal `FluxArray` and hands them to the subscriber immediately — the subscriber's `request(50)` does not reach back to the source because there is nothing to slow it down.

`limitRate(100)` wraps the upstream in a `FluxLimitRate` operator that:
- Requests 100 elements from upstream at a time
- Refills when the buffer drops to 75% consumed (the "replenish threshold")
- Signals only as many downstream as have been requested

This keeps the in-flight window bounded even if the subscriber is slow.

## Debugging

**Symptom:** `StepVerifier` test times out rather than failing immediately.
**Cause:** The Flux is cold — it doesn't emit until subscribed. If the subscription never completes (infinite demand + no limit), `block()` can hang.
**Fix:** Add `.take(100)` before `.collectList().block()` in your own tests to cap consumption.

**Symptom:** `onBackpressureBuffer` variant throws `reactor.core.Exceptions$OverflowException`.
**Cause:** Buffer is too small for the burst. The buffer fills, then overflow strategy fires. `DROP_OLDEST` silently drops; `ERROR` throws.
**Fix:** Increase buffer size or combine with `limitRate` upstream to prevent the burst.

## Verify

```bash
bash courses/course-41-java-spring-boot/challenges/02-webflux-backpressure/verify.sh
```

All assertions green → flag printed.
