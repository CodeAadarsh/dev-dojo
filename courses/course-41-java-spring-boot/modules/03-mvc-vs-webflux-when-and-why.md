# MVC vs WebFlux — When and Why

Monzo processes roughly 100k concurrent WebSocket connections for real-time push notifications to mobile clients. A thread-per-request model at that scale would require 100k threads at approximately 1MB stack each — 100GB of RAM just for thread stacks. WebFlux's event-loop model runs the same workload on a handful of threads whose count matches CPU cores, not connection count.

This module explains the mechanics of both models, when the reactive model actually wins, and the sharp edges that make WebFlux harder to operate than it looks on a conference slide.

---

## 1. The Servlet (Thread-Per-Request) Model

Spring MVC runs on a Servlet container — Tomcat by default. Every HTTP request is assigned an OS thread from the container's thread pool for its entire duration.

```
┌─────────────────────────────────────────────────────────────────────┐
│                     Tomcat Thread Pool (default: 200 threads)       │
│                                                                     │
│  Request 1 ──► Thread-1  [parse → controller → DB query → respond] │
│  Request 2 ──► Thread-2  [parse → controller → DB query → respond] │
│  ...                                                                │
│  Request 200 ► Thread-200 [parse → ...]                             │
│                                                                     │
│  Request 201 ──► QUEUE (acceptCount limit, default 100)             │
│  Request 302 ──► HTTP 503 Service Unavailable (queue full)          │
└─────────────────────────────────────────────────────────────────────┘
```

**Thread pool exhaustion:** At 200 threads × 100ms average DB latency, throughput ceiling = 2000 RPS. At 200 threads × 1000ms (slow DB), ceiling = 200 RPS. The bottleneck is never CPU — it's idle threads blocked on I/O, holding their stack memory.

**When this is fine:** CPU-bound workloads, simple CRUD services with fast DB queries, teams without reactive expertise, services using JDBC (blocking). Thread-per-request is extremely debuggable — a stack trace shows exactly what a request is doing.

**Tuning knobs:**
```yaml
server:
  tomcat:
    threads:
      max: 400          # default 200; don't go above 1000 without profiling
      min-spare: 20     # kept-alive idle threads
    accept-count: 200   # queue depth before 503
    connection-timeout: 20000
```

---

## 2. Reactive Streams Specification

Reactive Streams (JVM) defines four interfaces: `Publisher<T>`, `Subscriber<T>`, `Subscription`, and `Processor<T,R>`.

The critical contract is **backpressure**: a `Subscriber` calls `Subscription.request(n)` to signal it can handle `n` more items. The `Publisher` must not emit more than `n`. Without this protocol, a fast producer overwhelms a slow consumer — the queue grows without bound and OOM kills the process.

```
Publisher ──request(100)──► Subscription ──onNext(item)×100──► Subscriber
                             │                                    │
                             └── only emit 100 items max ────────┘
                             backpressure is cooperative — both sides honour it
```

This matters for database cursors (publisher = DB rows, subscriber = network), SSE streams, and file chunking. HTTP clients that don't implement backpressure (old `RestTemplate`) cannot participate in this protocol.

---

## 3. Project Reactor — Mono, Flux, Assembly vs Subscription

**`Mono<T>`:** Emits 0 or 1 item then completes or errors. Maps to a single DB row, a single HTTP response.

**`Flux<T>`:** Emits 0-N items then completes or errors. Maps to a result set, a stream of events, paginated records.

**Assembly time vs subscription time:** Defining a `Flux` chain does nothing until someone subscribes. The operators are assembled into a linked list of operators (the pipeline). Subscription triggers the actual execution.

```java
Flux<String> names = Flux.just("alice", "bob", "carol")
        .filter(n -> n.startsWith("a"))
        .map(String::toUpperCase);
// At this point: nothing has run. The pipeline is assembled, not executed.

names.subscribe(System.out::println);
// Now it runs: filter → map → println
```

**Cold vs hot publishers:**
- **Cold:** Each subscriber gets its own private stream from the beginning. `Flux.fromIterable(list)`, database query results. Resubscribing re-executes the query.
- **Hot:** The stream exists independently of subscribers. New subscribers see only future events. Kafka topic consumption, WebSocket message feeds, `Sinks.Many`. Late subscribers miss past items.

---

## 4. Schedulers — Where Code Runs

Reactor operators run on the thread that subscribed unless you redirect them with `publishOn` or `subscribeOn`.

| Scheduler | Thread pool | Use for |
|---|---|---|
| `Schedulers.parallel()` | Fixed pool = CPU core count | CPU-bound computation |
| `Schedulers.boundedElastic()` | Elastic, max 10×CPU threads, queue up to 100k | Blocking I/O wrapped in reactive |
| `Schedulers.single()` | Single background thread | Sequential coordination |
| `Schedulers.immediate()` | Current thread | Testing, synchronous |

**`publishOn` vs `subscribeOn`:**
- `publishOn(scheduler)`: Downstream operators (after the `publishOn`) run on `scheduler`.
- `subscribeOn(scheduler)`: The source subscription and upstream operators run on `scheduler`. Affects where the source executes, not where you consume.

```java
Flux.fromCallable(this::blockingDbCall)       // runs on boundedElastic
    .subscribeOn(Schedulers.boundedElastic())  // source runs here
    .map(this::transformResult)                // runs on boundedElastic (still upstream)
    .publishOn(Schedulers.parallel())          // downstream switches to parallel pool
    .map(this::cpuIntensiveOp)                 // runs on parallel pool
    .subscribe(result -> log.info("{}", result));
```

**Never block on a Reactor thread (`parallel()` or `single()`):** Blocking an event-loop thread stalls every coroutine scheduled on it. Wrap blocking calls with `Mono.fromCallable(() -> blockingOp()).subscribeOn(Schedulers.boundedElastic())`.

---

## 5. Backpressure Operators

| Operator | Behaviour when producer > consumer |
|---|---|
| `limitRate(n)` | Requests `n` items from upstream at a time; re-requests at 75% consumed |
| `onBackpressureBuffer(maxSize)` | Buffers up to `maxSize` items; `OverflowException` if full |
| `onBackpressureDrop(handler)` | Drops items that arrive faster than consumer can handle |
| `onBackpressureLatest()` | Keeps only the latest item when overflowing |

Without any backpressure strategy, a `Flux` that emits faster than the subscriber consumes will queue items in an unbounded internal buffer until OOM.

---

## 6. When WebFlux Actually Wins (and Loses)

**WebFlux wins:**
- Thousands of concurrent long-lived connections: SSE, WebSocket, long-polling.
- I/O-bound fan-out: calling 5 downstream services and merging responses with `Mono.zip()` — parallelism without 5 threads.
- Streaming large responses: stream DB rows to HTTP without buffering the full result set.
- Gateway / proxy services: Netty + WebFlux with `WebClient` can handle 10× more concurrent proxied connections vs Tomcat + `RestTemplate` at the same memory budget.

**WebFlux loses:**
- JDBC drivers are blocking — wrapping `JdbcTemplate` in `Mono.fromCallable` on `boundedElastic` just recreates thread-per-request inside the elastic pool.
- CPU-bound workloads: reactive overhead (operator chain allocation, context propagation) adds latency.
- `ThreadLocal` dependencies: Spring Security's `SecurityContextHolder`, MDC logging context, Hibernate's `EntityManager` — all rely on `ThreadLocal`. They break silently in reactive because the thread changes mid-chain.
- Stack traces become unreadable chains of lambda references. Reactor's debug mode (`Hooks.onOperatorDebug()`) or `BlockHound` helps but adds overhead.

---

## Code Snippet 1 — SSE Endpoint with Backpressure

```java
package com.example.webflux;

import org.springframework.http.MediaType;
import org.springframework.http.codec.ServerSentEvent;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;

import java.time.Duration;
import java.util.concurrent.atomic.AtomicLong;

@RestController
@RequestMapping("/stream")
public class EventStreamController {

    private final AtomicLong counter = new AtomicLong();

    /**
     * SSE endpoint: emits one event per 10ms indefinitely.
     * limitRate(100) requests 100 items at a time from the upstream Flux,
     * re-requesting when 75% (75 items) are consumed — prevents the upstream
     * from buffering millions of items if the downstream is slow.
     */
    @GetMapping(value = "/events", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
    public Flux<ServerSentEvent<String>> streamEvents() {
        return Flux.interval(Duration.ofMillis(10))
                .limitRate(100)                                     // backpressure gate
                .map(tick -> ServerSentEvent.<String>builder()
                        .id(String.valueOf(counter.incrementAndGet()))
                        .event("metric")
                        .data("value=" + (Math.random() * 100))
                        .build())
                .doOnSubscribe(sub -> System.out.println("SSE client connected"))
                .doOnCancel(() -> System.out.println("SSE client disconnected"));
    }

    /**
     * Example: parallel fan-out with Mono.zip — 3 downstream calls, all concurrent,
     * result merged when all complete. Total latency = max(latency1, latency2, latency3).
     */
    @GetMapping("/dashboard")
    public Flux<String> dashboard(org.springframework.web.reactive.function.client.WebClient webClient) {
        var orders = webClient.get().uri("/api/orders/count").retrieve().bodyToMono(String.class);
        var revenue = webClient.get().uri("/api/revenue/today").retrieve().bodyToMono(String.class);
        var alerts = webClient.get().uri("/api/alerts/active").retrieve().bodyToMono(String.class);

        return reactor.core.publisher.Mono.zip(orders, revenue, alerts)
                .flatMapMany(tuple -> Flux.just(
                        "orders=" + tuple.getT1(),
                        "revenue=" + tuple.getT2(),
                        "alerts=" + tuple.getT3()
                ));
    }
}
```

---

## Code Snippet 2 — WebClient with Retry, Timeout, and Error Handling

```java
package com.example.webflux;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.stereotype.Service;
import org.springframework.web.reactive.function.client.WebClient;
import org.springframework.web.reactive.function.client.WebClientResponseException;
import reactor.core.publisher.Mono;
import reactor.util.retry.Retry;

import java.time.Duration;

@Service
public class DownstreamClient {

    private static final Logger log = LoggerFactory.getLogger(DownstreamClient.class);

    private final WebClient webClient;

    public DownstreamClient(WebClient.Builder builder) {
        this.webClient = builder
                .baseUrl("https://api.internal.example.com")
                .build();
    }

    public Mono<OrderSummary> getOrderSummary(String orderId) {
        return webClient.get()
                .uri("/orders/{id}", orderId)
                .retrieve()
                // 4xx errors become Mono.error(WebClientResponseException)
                // 5xx errors become Mono.error(WebClientResponseException.ServerError)
                .onStatus(status -> status.is4xxClientError(),
                        response -> response.bodyToMono(String.class)
                                .map(body -> new OrderNotFoundException("Order not found: " + orderId)))
                .bodyToMono(OrderSummary.class)
                // Retry on 5xx and connection errors — NOT on 4xx (they won't self-heal)
                .retryWhen(Retry.backoff(3, Duration.ofMillis(100))
                        .maxBackoff(Duration.ofSeconds(2))
                        .filter(throwable -> !(throwable instanceof OrderNotFoundException))
                        .doBeforeRetry(signal -> log.warn("Retrying order {} attempt {}",
                                orderId, signal.totalRetries() + 1)))
                // Hard deadline: cancel if no response within 5s total
                .timeout(Duration.ofSeconds(5),
                        Mono.error(new DownstreamTimeoutException("Order service timed out for " + orderId)))
                // Fallback for timeout/retries-exhausted
                .onErrorResume(DownstreamTimeoutException.class,
                        ex -> Mono.just(OrderSummary.unavailable(orderId)));
    }

    public record OrderSummary(String orderId, double total, String status) {
        public static OrderSummary unavailable(String id) {
            return new OrderSummary(id, 0, "UNAVAILABLE");
        }
    }

    public static class OrderNotFoundException extends RuntimeException {
        public OrderNotFoundException(String msg) { super(msg); }
    }

    public static class DownstreamTimeoutException extends RuntimeException {
        public DownstreamTimeoutException(String msg) { super(msg); }
    }
}
```

---

## Debugging

| Symptom | Likely cause | Fix |
|---|---|---|
| `BlockingOperationError` or high latency spikes | Blocking call on a reactor thread (`parallel()` or `single()`) | Wrap blocking code in `Mono.fromCallable(...).subscribeOn(Schedulers.boundedElastic())` |
| `reactor.core.Exceptions$OverflowException: The receiver is overrun by more signals than expected` | Backpressure overflow — no buffer/drop strategy | Add `.onBackpressureBuffer(1024)` or `.limitRate(100)` before the slow consumer |
| MDC logging fields disappear mid-chain | `ThreadLocal` MDC is not propagated across thread switches | Use Reactor context + a custom `Context.of("traceId", ...)` and retrieve in operators |
| `java.lang.IllegalStateException: Scheduler worker can't be shared` | Calling `block()` inside a reactive pipeline | Never call `.block()` inside a `Flux`/`Mono` chain; restructure to stay reactive |
| `Subscription has already been terminated` | Subscribing to a cold `Mono` twice | Use `.cache()` to convert a cold publisher to a hot replayable one |
| Stack traces are unreadable lambda chains | Reactor's default non-debug mode | Add `Hooks.onOperatorDebug()` in dev; use `reactor.tools:reactor-tools` with `ReactorDebugAgent.install()` in production |
| `WebClient` connection refused but service is up | DNS resolution difference between reactive/netty and JVM default | Netty uses its own DNS resolver; set `io.netty.resolver.DefaultAddressResolverGroup` or configure `HttpClient` with custom resolver |

---

## Checkpoint

1. **A Tomcat server has 200 threads and each request takes 500ms (blocked on DB). What is the maximum RPS? What happens to request 201?**
   > 200 threads / 0.5s = 400 RPS ceiling. Request 201 enters the `acceptCount` queue (default 100 more). Request 302 receives a TCP connection reset or HTTP 503.

2. **What is the difference between `publishOn` and `subscribeOn`?**
   > `subscribeOn` affects the upstream source execution thread. `publishOn` switches the execution context for all downstream operators from that point forward. For a source that runs blocking code, `subscribeOn(boundedElastic())` is usually correct.

3. **Why is wrapping JDBC in `Mono.fromCallable(...).subscribeOn(Schedulers.boundedElastic())` not a true reactive solution?**
   > The JDBC call still blocks a thread — now a thread from `boundedElastic` instead of Tomcat's thread pool. You avoid starving the event loop, but thread utilisation is similar to MVC. For true non-blocking you need R2DBC.

4. **What is a cold publisher? Give two examples. What makes a publisher hot?**
   > Cold: each subscriber triggers independent execution from scratch. Examples: `Flux.fromIterable()`, `WebClient` HTTP call. Hot: stream exists independently of subscribers; late subscribers miss past events. Examples: `Sinks.Many`, Kafka consumer wrapped in `Flux.create`.

5. **What does `limitRate(100)` do, and what problem does it solve?**
   > Requests 100 items from upstream at a time, re-requests when 75 are consumed. Prevents an unbounded producer from outpacing a slow consumer and exhausting memory in an internal buffer.

6. **Name two things that break when you migrate a Spring MVC service to WebFlux without changing the code.**
   > `SecurityContextHolder` (uses `ThreadLocal`, lost on thread switch) and `EntityManager` / Hibernate session (also `ThreadLocal`-bound). Both require reactive-specific alternatives (reactive security context, R2DBC).

7. **When is WebFlux a worse choice than Spring MVC, even for a high-concurrency service?**
   > When the service is CPU-bound (reactive overhead adds latency without concurrency benefit), when the team lacks reactive expertise (debugging is significantly harder), or when it uses blocking libraries (JDBC, synchronous SDKs) that cannot be easily made non-blocking.

➡ Next: **Data Access at Scale** — N+1 queries, fetch strategies, and HikariCP pool sizing with Little's Law.
