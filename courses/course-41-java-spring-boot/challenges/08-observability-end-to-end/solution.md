# Solution — Observability End-to-End

## Three changes required

### 1. `pom.xml` — add Prometheus registry

```xml
<dependency>
  <groupId>io.micrometer</groupId>
  <artifactId>micrometer-registry-prometheus</artifactId>
</dependency>
```

This adds `PrometheusMeterRegistry` to the application context. Spring Boot auto-configuration detects it and registers it as the active `MeterRegistry`. Without this dependency, `spring-boot-starter-actuator` provides a `SimpleMeterRegistry` that exposes metrics via `/actuator/metrics` (JSON) but not in Prometheus text format.

### 2. `application.properties` — expose the endpoint and enable histograms

```properties
management.endpoints.web.exposure.include=prometheus,health,info
management.metrics.distribution.percentiles-histogram.http.server.requests=true
```

By default, Spring Boot only exposes `health` over HTTP. The first property adds `prometheus` to the list.

The second property switches Spring Boot's HTTP request `Timer` from recording only `count` and `total time` to recording cumulative histogram buckets. Each bucket is a `_bucket{le="0.005"}` time-series counting how many requests completed within that threshold. Prometheus's `histogram_quantile(0.95, rate(http_server_requests_seconds_bucket[5m]))` computes p95 from these at query time.

### 3. `OrderController.java` — custom business counter

```java
package com.dojo.obs;

import io.micrometer.core.instrument.Counter;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import java.util.Map;

@RestController
@RequestMapping("/orders")
public class OrderController {

    private final Counter ordersCreatedCounter;

    public OrderController(MeterRegistry meterRegistry) {
        this.ordersCreatedCounter = Counter.builder("orders_created_total")
                .tag("status", "success")
                .description("Total number of orders successfully created")
                .register(meterRegistry);
    }

    @PostMapping
    public ResponseEntity<Map<String, String>> createOrder(@RequestBody Map<String, String> body) {
        ordersCreatedCounter.increment();
        return ResponseEntity.status(HttpStatus.CREATED)
                .body(Map.of("id", "order-123", "status", "created"));
    }
}
```

## Why each design choice

**Constructor injection, not `@Autowired` field.**
Constructor injection makes the dependency explicit and the class testable without a Spring context — pass a `SimpleMeterRegistry` in a unit test. Field injection hides the dependency.

**`Counter.builder(...).register(meterRegistry)` in the constructor, not inside the method.**
If you call `meterRegistry.counter("orders_created_total")` inside `createOrder()`, Micrometer performs a registry lookup on every request. For high-throughput services this is a measurable overhead. Build the counter once and cache the reference.

**`.tag("status", "success")`.**
Tags turn a single counter into a dimensional metric. Later you can add `tag("status", "rejected")` for fraud-declined orders or `tag("status", "duplicate")` for idempotency rejections — and Grafana can sum or filter by dimension without changing the metric name.

**High-cardinality tag warning.**
Never use user IDs, request IDs, or order IDs as tag values — each unique value creates a new time-series. Prometheus stores metrics in memory and on disk per series. A tag with 1 million unique values creates 1 million series for one counter, which crashes most Prometheus instances. `status` is safe because it has a bounded number of values.

## Verifying in the browser

After implementing and running the app:

```bash
# Start the app
cd ~/.kube-dojo-work/course-41/08-observability-end-to-end
mvn spring-boot:run

# In another terminal — make a request to register the counter
curl -s -X POST http://localhost:8080/orders -H "Content-Type: application/json" -d '{"name":"test"}'

# Fetch metrics
curl -s http://localhost:8080/actuator/prometheus | grep orders_created_total
# orders_created_total{status="success",} 1.0

curl -s http://localhost:8080/actuator/prometheus | grep http_server_requests_seconds_bucket | head -5
# http_server_requests_seconds_bucket{exception="none",method="POST",outcome="SUCCESS",...,le="0.005",} 1.0
# http_server_requests_seconds_bucket{exception="none",method="POST",outcome="SUCCESS",...,le="0.01",} 1.0
```
