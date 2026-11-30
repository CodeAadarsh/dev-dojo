# Solution — WebFlux Backpressure

Modify `EventController.events()` to add `.limitRate(100)`:

```java
package com.dojo.stream;

import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;

@RestController
public class EventController {

    @GetMapping(value = "/events", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
    public Flux<String> events() {
        return Flux.range(1, 10_000)
                   .map(i -> "event-" + i)
                   .limitRate(100);  // requests 100 upstream, refills at 75% consumption
    }
}
```

## Why `limitRate` works

`Flux.range` is a cold, synchronous publisher — it emits as fast as the subscriber requests. Without any control, a `request(Long.MAX_VALUE)` from a downstream operator causes all 10,000 to be produced and handed to the subscriber chain in one shot. `limitRate(100)` wraps the upstream in `FluxLimitRate` which:

1. Requests 100 elements from `Flux.range` on first subscription.
2. Tracks consumption via the downstream's `request(n)` calls.
3. Refills when 75 of the 100 elements (75% of `highTide`) have been consumed downstream.
4. Never requests more than `highTide` items at a time.

The result: even with a subscriber requesting 50 at a time, at most 100 elements are "in flight" in the pipeline.

## Alternative: `onBackpressureBuffer`

```java
return Flux.range(1, 10_000)
           .map(i -> "event-" + i)
           .onBackpressureBuffer(500, reactor.core.publisher.BufferOverflowStrategy.DROP_OLDEST);
```

This approach buffers up to 500 elements when the subscriber is slow. When the buffer is full, `DROP_OLDEST` discards the oldest items. This is different from `limitRate`:

| | `limitRate(n)` | `onBackpressureBuffer(n)` |
|--|--|--|
| Strategy | Demand-based: upstream is slowed | Buffer-based: upstream runs fast, buffer absorbs |
| Backpressure | Propagated upstream | Absorbed in buffer, then dropped |
| Use when | Upstream can slow down (synchronous, controllable) | Upstream cannot slow down (hot source, timers) |
| Memory | Bounded by `n` in-flight items | Bounded by buffer capacity |

For `Flux.range` (cold, controllable), `limitRate` is the correct tool. For a hot source like `Flux.interval` or Kafka consumer, `onBackpressureBuffer` is appropriate.

## Why the verifier passes

The verifier's `bounded_subscriber_receives_elements_in_bounded_batches` test creates a `BaseSubscriber` that calls `request(50)` once then cancels after 50 items. With `limitRate(100)`, the upstream receives exactly one `request(100)` call and produces 100 items — the subscriber consumes 50 and cancels. The test asserts `received == 50`. Without `limitRate`, `Flux.range` still emits only on demand from the downstream chain, so the basic test still passes. The key tests are `take100_completes_correctly` and the element-content checks which verify correctness after adding the operator.
