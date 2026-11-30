# Observability End-to-End

A monitoring gap report from SAP AI Core: *"Model inference throughput dropped 10% at 14:30. We noticed at 18:45 when a customer reported degraded responses. We had no metric for token throughput per model. We had no latency histogram. We had no alert. We had logs, but only INFO-level, unsearchable. By the time we correlated logs with deployment timestamps, 4 hours had passed."*

The starter service has `spring-boot-starter-actuator` but no Prometheus registry — `GET /actuator/metrics` works, but nothing scrapes it. There is no percentile histogram and no business counter.

## Context

`setup.sh` plants a Spring Boot app:

```
~/.kube-dojo-work/course-41/08-observability-end-to-end/
├── pom.xml                              (actuator included, no prometheus registry)
├── src/main/java/com/dojo/obs/
│   ├── ObsApplication.java
│   └── OrderController.java            ← add MeterRegistry + counter here
└── src/main/resources/application.properties  ← add management config here
```

## Mission

Three changes — in order of impact:

**1. Add the Prometheus registry dependency to `pom.xml`:**

```xml
<dependency>
  <groupId>io.micrometer</groupId>
  <artifactId>micrometer-registry-prometheus</artifactId>
</dependency>
```

No version needed — spring-boot-starter-parent manages it.

**2. Configure `application.properties`:**

```properties
management.endpoints.web.exposure.include=prometheus,health
management.metrics.distribution.percentiles-histogram.http.server.requests=true
```

The first line exposes `/actuator/prometheus`. The second enables histogram buckets for HTTP latency, which lets Grafana compute p50/p95/p99 from the `_bucket` series.

**3. Add a business counter in `OrderController`:**

Inject `MeterRegistry` via constructor, create a `Counter` named `orders_created_total`, increment it on each `POST /orders`.

## What verify.sh checks

| Check | Condition | Error if fails |
|-------|-----------|----------------|
| `/actuator/prometheus` | Returns HTTP 200 | Add `micrometer-registry-prometheus` dep + expose endpoint |
| Response body | Contains `http_server_requests_seconds_bucket` | Add `percentiles-histogram.http.server.requests=true` |
| Response body | Contains `orders_created_total` | Add `Counter.builder("orders_created_total")...register(meterRegistry)` |

## Run

```bash
cd ~/.kube-dojo-work/course-41/08-observability-end-to-end
# edit pom.xml, application.properties, and OrderController.java
bash courses/course-41-java-spring-boot/challenges/08-observability-end-to-end/verify.sh
```

## Why histogram buckets matter

A gauge or counter tells you the rate of requests. A `Timer` with histogram buckets tells you the distribution. Prometheus stores cumulative bucket counts (`_bucket{le="0.005"}`) and from them Grafana computes `histogram_quantile(0.95, ...)` without storing every request time. Without `percentiles-histogram=true`, Spring Boot only records count and total time — p95 is not computable from those.

## Why a custom business counter matters

`http_server_requests_seconds` measures HTTP calls. It tells you that POST `/orders` was called 1,000 times. It does not tell you that 300 of those orders were rejected for fraud. `Counter.builder("orders_created_total").tag("status", "success")` is a business metric. It answers: *"how many good orders per second am I producing?"* — which is what the SAP AI Core team needed for token throughput.
