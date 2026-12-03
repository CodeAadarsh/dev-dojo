# Java/Spring Boot at Scale — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 20-28 h  
> **Prerequisites:** Java 11+, Maven or Gradle, Spring Boot basics, Docker + kind for deploy labs  
> **Topics:** java, spring-boot, jvm, webflux, observability, resilience4j, micrometer, sap

---

## About This Course

JVM production mastery for engineers who already ship Spring Boot services. Skip bean definitions — go deep on JVM memory layout and JIT, WebFlux reactive internals and backpressure, Spring Data N+1 and HikariCP sizing, Resilience4j circuit breakers and bulkheads, Micrometer/OpenTelemetry observability, GC tuning (G1/ZGC/Shenandoah), and lean container builds with layered JARs + jlink. SAP Cloud Foundry deployment context included throughout.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: JVM and the Runtime

SAP S/4HANA Cloud runs thousands of JVM processes serving concurrent finance workloads. A 300ms stop-the-world GC pause on a document-posting endpoint triggers timeout cascades across dependent services — Accounts Payable, Cost Center Allocation, and the audit trail all wait behind the stalled thread pool. Understanding what the JVM is actually doing underneath Spring Boot is the difference between guessing at flags and knowing which knob to turn.

### Module 02: Spring Core Done Right

Netflix's microservice platform runs thousands of Spring ApplicationContext instances; every proxy misconfiguration or lifecycle misunderstanding in a shared library propagates to hundreds of dependent services simultaneously. A `@Transactional` self-invocation bug in a payment-ledger service silently skipped transaction boundaries for three weeks before a reconciliation job detected a balance discrepancy — the proxy was bypassed, the method ran, but the database writes were never committed as a unit.

### Module 03: MVC vs WebFlux — When and Why

Monzo processes roughly 100k concurrent WebSocket connections for real-time push notifications to mobile clients. A thread-per-request model at that scale would require 100k threads at approximately 1MB stack each — 100GB of RAM just for thread stacks. WebFlux's event-loop model runs the same workload on a handful of threads whose count matches CPU cores, not connection count.

### Module 04: Data Access at Scale

SAP S/4HANA Cloud's Document Management Service serves millions of metadata lookups per hour across hundreds of SAP customer tenants. An N+1 query pattern on the document–tag–category entity graph was issuing 500k DB round trips per minute at peak — a single JPQL `JOIN FETCH` annotation reduced it to 5k round trips and cut p99 latency from 800ms to 40ms without changing any business logic.

### Module 05: Resilience and Service Boundaries

Uber's payment service uses circuit breakers to prevent a slow payment provider from cascading into ride request failures. Without explicit boundaries, a 2-second timeout on one dependency holds all 200 Tomcat threads, starving every other endpoint and turning a partial outage into a full-service blackout. Resilience4j gives Spring Boot a composable fault-tolerance toolkit — circuit breaker, bulkhead, retry, rate limiter, and time limiter — that you layer declaratively via annotations.

### Module 06: Observability with Micrometer

SAP AI Core's LLM inference pipeline uses Micrometer + Prometheus + Grafana to detect token throughput regressions within 30 seconds of a deployment. Without dimensional metrics, a 10% latency increase on one model endpoint was invisible for 4 hours because all requests were averaged together — the slow model was hidden by the fast ones. Micrometer gives you a vendor-neutral metrics facade; tags give you the dimensions to slice by service, region, model, or status code.

### Module 07: GC and Performance Tuning

Netflix runs ZGC on its media delivery service with 100 GB heaps to keep GC pause times under 1 ms, ensuring smooth streaming start times globally. SAP BTP's high-throughput event processing service saw a 40% throughput increase after switching from G1GC to ZGC and fixing allocation hotspots identified with async-profiler — the allocation churn from short-lived `StringBuilder` chains was creating 2 GB/s of garbage pressure, forcing minor GCs every 200 ms.

### Module 08: Build, Containers, and Cloud Foundry

SAP BTP runs thousands of Spring Boot services across Cloud Foundry and Kubernetes; a 450 MB fat JAR deployed to CF costs 45 seconds of push time and 450 MB of memory baseline — a layered JAR combined with a jlink custom JRE cuts this to 180 MB and starts 2× faster. This module covers every step from `mvn package` to a production-grade container and CF/K8s deployment, including the SAP-specific Cloud Foundry context your team ships to daily.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Fix the N+1 Query | Medium | verifier | 35 min | 30 pts |
| 2 | WebFlux Backpressure | Hard | verifier | 45 min | 40 pts |
| 3 | Transactional Self-Invocation | Medium | verifier | 30 min | 30 pts |
| 4 | Circuit Breaker Sanity | Hard | verifier | 50 min | 45 pts |
| 5 | GC Pause Detective | Hard | discovery | 40 min | 40 pts |
| 6 | HikariCP Correct Sizing | Medium | discovery | 25 min | 25 pts |
| 7 | Build a Lean Container Image | Medium | verifier | 45 min | 35 pts |
| 8 | Observability End-to-End | Hard | verifier | 60 min | 50 pts |

### Challenge Objectives

**1. Fix the N+1 Query:** Eliminate an N+1 query pattern on Order/LineItem so that fetching 100 orders hits the database exactly twice — once per table.
**2. WebFlux Backpressure:** Add backpressure to a reactive Flux endpoint that emits 10,000 events, so a slow subscriber cannot cause OutOfMemoryError or overflow.
**3. Transactional Self-Invocation:** Fix the @Transactional self-invocation bug so that calling a @Transactional(REQUIRES_NEW) method from within the same bean actually creates a new, independent transaction.
**4. Circuit Breaker Sanity:** Configure Resilience4j circuit breaker + semaphore bulkhead + timeout so a flaky 2-second downstream causes fast-fails rather than thread exhaustion.
**5. GC Pause Detective:** Analyze a provided GC log and heap dump summary to identify the three root causes of excessive GC pauses in a G1GC Java service.
**6. HikariCP Correct Sizing:** Apply Little's Law and the Wooldridge connection pool formula to compute the correct HikariCP maximumPoolSize for a given workload, then submit the answer to unlock the flag.
**7. Build a Lean Container Image:** Reduce a Spring Boot app container image from 420MB to ≤ 180MB using a multi-stage Dockerfile with layered JAR extraction and JRE-only runtime.
**8. Observability End-to-End:** Add Micrometer Prometheus metrics to a Spring Boot service: expose /actuator/prometheus with HTTP latency percentile histograms and a custom business counter.

---

## Suggested Learning Order

```
Module 1: JVM and the Runtime
  ↓
Module 2: Spring Core Done Right
  ↓
Module 3: MVC vs WebFlux — When and Why
  ↓
Module 4: Data Access at Scale
  ↓
Module 5: Resilience and Service Boundaries
  ↓
Module 6: Observability with Micrometer
  ↓
Module 7: GC and Performance Tuning
  ↓
Module 8: Build, Containers, and Cloud Foundry
  ↓
Challenge 1: Fix the N+1 Query
  ↓
Challenge 2: WebFlux Backpressure
  ↓
Challenge 3: Transactional Self-Invocation
  ↓
Challenge 4: Circuit Breaker Sanity
  ↓
Challenge 5: GC Pause Detective
  ↓
Challenge 6: HikariCP Correct Sizing
  ↓
Challenge 7: Build a Lean Container Image
  ↓
Challenge 8: Observability End-to-End
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
