# Observability with Micrometer

SAP AI Core's LLM inference pipeline uses Micrometer + Prometheus + Grafana to detect token throughput regressions within 30 seconds of a deployment. Without dimensional metrics, a 10% latency increase on one model endpoint was invisible for 4 hours because all requests were averaged together — the slow model was hidden by the fast ones. Micrometer gives you a vendor-neutral metrics facade; tags give you the dimensions to slice by service, region, model, or status code.

---

## 1. Micrometer Architecture

Micrometer is an application metrics facade, analogous to SLF4J for logging. Your code records to a `MeterRegistry`; a backend-specific implementation (`PrometheusMeterRegistry`, `OpenTelemetryMeterRegistry`, etc.) handles the actual format.

```
Application code
      │  meterRegistry.counter(...).increment()
      ▼
MeterRegistry (interface)
      │
CompositeMeterRegistry (fan-out to multiple registries)
      ├── PrometheusMeterRegistry → /actuator/prometheus
      └── OtlpMeterRegistry → OTLP endpoint (Grafana Alloy / OTel Collector)
```

Auto-configuration with Spring Boot 3:

```xml
<!-- spring-boot-starter-actuator pulls in micrometer-core -->
<dependency>
  <groupId>org.springframework.boot</groupId>
  <artifactId>spring-boot-starter-actuator</artifactId>
</dependency>
<dependency>
  <groupId>io.micrometer</groupId>
  <artifactId>micrometer-registry-prometheus</artifactId>
</dependency>
```

```yaml
management:
  endpoints:
    web:
      exposure:
        include: prometheus,health,info,metrics
  metrics:
    distribution:
      percentiles-histogram:
        http.server.requests: true       # enables Prometheus histogram buckets
      slo:
        http.server.requests: 50ms,100ms,200ms,500ms,1s   # custom SLO buckets
  endpoint:
    prometheus:
      enabled: true
```

The `PrometheusMeterRegistry` is auto-configured as soon as `micrometer-registry-prometheus` is on the classpath. No `@Bean` required.

---

## 2. Meter Types

| Type | Use for | Prometheus exposition |
|------|---------|----------------------|
| `Counter` | monotonically increasing counts (requests, errors) | `_total` suffix |
| `Gauge` | point-in-time value (queue depth, active connections) | raw gauge |
| `Timer` | duration measurements with count + sum + histogram | `_seconds_bucket`, `_seconds_count`, `_seconds_sum` |
| `DistributionSummary` | distribution of values (payload size, scores) | `_bucket`, `_count`, `_sum` |
| `LongTaskTimer` | currently-running tasks duration | `_active_count`, `_duration_seconds` |

```java
// Counter — increment on each event
Counter errorCounter = Counter.builder("payment.errors")
        .tag("type", "timeout")
        .description("Payment processing errors by type")
        .register(meterRegistry);
errorCounter.increment();

// Timer with Sample — start/stop pattern for wrapping external calls
Timer.Sample sample = Timer.start(meterRegistry);
try {
    externalService.call();
} finally {
    sample.stop(Timer.builder("external.call.duration")
            .tag("service", "inventory")
            .register(meterRegistry));
}

// Gauge — bind to a live object; Micrometer polls on scrape
Gauge.builder("queue.depth", workQueue, Queue::size)
        .tag("queue", "payment-processing")
        .register(meterRegistry);
```

**Never use `Timer.record(Runnable)` for async operations** — it records zero because the future hasn't completed. Use `Timer.Sample.start()` and `sample.stop()` around the future's `thenApply` / `doOnNext`.

---

## 3. High Cardinality Trap

Tags are dimensions in Prometheus's time-series model. Each unique combination of tag values creates a new time series. User IDs, trace IDs, or request IDs as tag values create millions of series — this is the high cardinality problem that crashes Prometheus's storage.

**Rules:**
- Tags must have bounded, low cardinality (< 100 distinct values per tag).
- Use: `status`, `method`, `endpoint` (normalized — `/orders/{id}` not `/orders/123`), `region`, `pod`.
- Never use: user ID, tenant ID, order ID, request ID, IP address.

Spring Boot's `WebMvcObservationFilter` automatically normalizes URI templates. If you're using `RestClient` or `WebClient`, they also normalize URIs from `{id}` patterns.

```java
// BAD — creates a time series per user: explodes to millions
meterRegistry.counter("api.calls", "userId", userId).increment();

// GOOD — bounded set of statuses
meterRegistry.counter("api.calls",
        "endpoint", "/orders",
        "status", String.valueOf(response.getStatusCode().value() / 100) + "xx"
).increment();
```

---

## 4. Custom ObservationHandler for Business Metrics

Micrometer Observation API (3.x) is the unified abstraction over metrics + tracing. An `ObservationHandler` intercepts every observation lifecycle event.

```java
package com.example.observability;

import io.micrometer.core.instrument.MeterRegistry;
import io.micrometer.observation.Observation;
import io.micrometer.observation.ObservationHandler;
import org.springframework.stereotype.Component;

@Component
public class HttpBusinessMetricsHandler implements ObservationHandler<Observation.Context> {

    private final MeterRegistry meterRegistry;

    public HttpBusinessMetricsHandler(MeterRegistry meterRegistry) {
        this.meterRegistry = meterRegistry;
    }

    @Override
    public void onStop(Observation.Context context) {
        // Extract HTTP-level key values set by Spring's ServerRequestObservationContext
        String outcome = context.getLowCardinalityKeyValue("outcome") != null
                ? context.getLowCardinalityKeyValue("outcome").getValue()
                : "UNKNOWN";
        String uri = context.getLowCardinalityKeyValue("uri") != null
                ? context.getLowCardinalityKeyValue("uri").getValue()
                : "unknown";

        meterRegistry.counter("http.business.requests",
                "outcome", outcome,
                "uri", uri
        ).increment();
    }

    @Override
    public boolean supportsContext(Observation.Context context) {
        return true;
    }
}
```

For service-level business metrics with `@Timed`:

```java
package com.example.service;

import io.micrometer.core.annotation.Timed;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.stereotype.Service;

@Service
public class OrderService {

    private final MeterRegistry meterRegistry;

    public OrderService(MeterRegistry meterRegistry) {
        this.meterRegistry = meterRegistry;
    }

    // @Timed creates a Timer named "order.processing" with extra tags
    @Timed(value = "order.processing", extraTags = {"component", "order-service"})
    public Order processOrder(CreateOrderRequest request) {
        // ... business logic
        Order order = buildOrder(request);

        // Manual counter for a business-level event
        meterRegistry.counter("orders.created",
                "currency", request.currency(),
                "channel", request.channel()
        ).increment();

        return order;
    }

    private Order buildOrder(CreateOrderRequest request) {
        return new Order(request.customerId(), request.items(), request.currency());
    }
}
```

`@Timed` requires `TimedAspect` bean — Spring Boot auto-configures it when `spring-boot-starter-aop` is present.

---

## 5. OpenTelemetry via micrometer-tracing

```xml
<dependency>
  <groupId>io.micrometer</groupId>
  <artifactId>micrometer-tracing-bridge-otel</artifactId>
</dependency>
<dependency>
  <groupId>io.opentelemetry</groupId>
  <artifactId>opentelemetry-exporter-otlp</artifactId>
</dependency>
```

```yaml
management:
  tracing:
    sampling:
      probability: 1.0        # 100% in dev; use 0.1 in production
  otlp:
    tracing:
      endpoint: http://otel-collector:4318/v1/traces
```

Spring Boot auto-configures the OTel SDK, the OTLP exporter, and the HTTP server/client instrumentation. The W3C `traceparent` header is propagated automatically on outbound `RestClient` and `WebClient` calls.

Manual span creation for a critical business operation:

```java
package com.example.tracing;

import io.micrometer.tracing.Span;
import io.micrometer.tracing.Tracer;
import org.springframework.stereotype.Component;

@Component
public class RiskEvaluator {

    private final Tracer tracer;

    public RiskEvaluator(Tracer tracer) {
        this.tracer = tracer;
    }

    public RiskScore evaluate(Transaction tx) {
        Span span = tracer.nextSpan()
                .name("risk.evaluation")
                .tag("transaction.type", tx.type())
                .tag("currency", tx.currency())
                .start();

        try (Tracer.SpanInScope ignored = tracer.withSpan(span)) {
            // All log statements inside here will include traceId automatically
            RiskScore score = runModel(tx);
            span.tag("risk.score", String.valueOf(score.value()));
            return score;
        } catch (Exception e) {
            span.error(e);
            throw e;
        } finally {
            span.end();
        }
    }

    private RiskScore runModel(Transaction tx) {
        return new RiskScore(0.05); // placeholder
    }
}
```

---

## 6. Structured Logging with Logback + MDC

The trace context is auto-inserted into MDC by micrometer-tracing. Configure Logback to include it:

**`src/main/resources/logback-spring.xml`**:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<configuration>
  <include resource="org/springframework/boot/logging/logback/defaults.xml"/>

  <springProfile name="!production">
    <appender name="CONSOLE" class="ch.qos.logback.core.ConsoleAppender">
      <encoder>
        <pattern>%d{HH:mm:ss.SSS} [%thread] %-5level %logger{36} traceId=%X{traceId} spanId=%X{spanId} - %msg%n</pattern>
      </encoder>
    </appender>
    <root level="INFO">
      <appender-ref ref="CONSOLE"/>
    </root>
  </springProfile>

  <springProfile name="production">
    <!-- JSON structured logs for Loki / Elastic ingestion -->
    <appender name="JSON" class="ch.qos.logback.core.ConsoleAppender">
      <encoder class="net.logstash.logback.encoder.LogstashEncoder">
        <includeMdcKeyName>traceId</includeMdcKeyName>
        <includeMdcKeyName>spanId</includeMdcKeyName>
        <includeMdcKeyName>userId</includeMdcKeyName>
        <fieldNames>
          <timestamp>@timestamp</timestamp>
        </fieldNames>
      </encoder>
    </appender>
    <root level="INFO">
      <appender-ref ref="JSON"/>
    </root>
  </springProfile>
</configuration>
```

Dependency for JSON logging:

```xml
<dependency>
  <groupId>net.logstash.logback</groupId>
  <artifactId>logstash-logback-encoder</artifactId>
  <version>7.4</version>
</dependency>
```

MDC propagation across async boundaries requires explicit copy. When using `@Async` or `CompletableFuture.supplyAsync`, MDC is not propagated automatically. Use a `TaskDecorator`:

```java
@Configuration
public class AsyncConfig implements AsyncConfigurer {

    @Override
    public Executor getAsyncExecutor() {
        ThreadPoolTaskExecutor executor = new ThreadPoolTaskExecutor();
        executor.setCorePoolSize(10);
        executor.setMaxPoolSize(50);
        executor.setTaskDecorator(runnable -> {
            Map<String, String> context = MDC.getCopyOfContextMap();
            return () -> {
                try {
                    if (context != null) MDC.setContextMap(context);
                    runnable.run();
                } finally {
                    MDC.clear();
                }
            };
        });
        executor.initialize();
        return executor;
    }
}
```

---

## Debugging

| Symptom | Cause | Fix |
|---------|-------|-----|
| `/actuator/prometheus` returns 404 | `prometheus` not in `management.endpoints.web.exposure.include` | Add `prometheus` to the include list |
| `Counter` increments but metric absent in Prometheus | Counter not registered — `meterRegistry.counter(...)` without `.register(meterRegistry)` returns a no-op | Always call `.register(meterRegistry)` or use the fluent builder which requires it |
| Prometheus scrape times out / OOM on scrape | High cardinality tags (user ID, request ID as tags) creating millions of time series | Audit tags with `meterRegistry.getMeters().size()` — if > 10,000 you have cardinality explosion. Remove high-cardinality tags |
| `traceId` is null/missing in logs | micrometer-tracing not on classpath, or MDC not populated | Add `micrometer-tracing-bridge-otel`; verify `%X{traceId}` in logback pattern |
| Trace context lost across `CompletableFuture.supplyAsync` | Thread pool switch clears MDC | Add `TaskDecorator` that copies MDC into the new thread (see section 6) |
| `@Timed` does nothing | `TimedAspect` bean not present | Spring Boot auto-configures it with AOP starter; check `spring-boot-starter-aop` is on classpath |

---

## Checkpoint

1. **What is the difference between `Timer.record(Runnable)` and `Timer.Sample`?**
   `Timer.record(Runnable)` measures synchronous code inline. `Timer.Sample.start()` / `sample.stop()` supports asynchronous workflows where the timer is started on one thread and stopped on another.

2. **Why is using a user ID as a Micrometer tag dangerous?**
   Each unique tag combination creates a new time series in Prometheus. With 1M users, `userId` as a tag creates 1M series — this exhausts Prometheus storage and causes scrape timeouts.

3. **What Maven dependency enables `/actuator/prometheus` with no additional configuration?**
   `micrometer-registry-prometheus`. Spring Boot auto-configures the `PrometheusMeterRegistry` and exposes the endpoint when the actuator is included.

4. **What is the relationship between `micrometer-tracing-bridge-otel` and the OTel SDK?**
   The bridge adapts the Micrometer Tracing API (`Tracer`, `Span`) to the OTel SDK's implementation. Your application code uses Micrometer's API; the bridge delegates to the OTel SDK which exports to your backend.

5. **How do you propagate trace context across a `CompletableFuture.supplyAsync` boundary?**
   Register a `TaskDecorator` on the `ThreadPoolTaskExecutor` that copies `MDC.getCopyOfContextMap()` before submission and restores it in the task body.

6. **Micrometer's `Gauge` vs `Counter` — when is Gauge the wrong choice for a request count?**
   A gauge is a point-in-time value that can go up or down. Request counts are monotonically increasing — use a `Counter`. Gauges cannot be used to compute rate-of-change accurately since they don't accumulate.

7. **What YAML property enables p50/p95/p99 percentile histograms for HTTP requests?**
   `management.metrics.distribution.percentiles-histogram.http.server.requests: true`. This enables `_bucket` histograms. Add `management.metrics.distribution.slo.http.server.requests` for custom SLO bucket boundaries.
