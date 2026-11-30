# Data Access at Scale

SAP S/4HANA Cloud's Document Management Service serves millions of metadata lookups per hour across hundreds of SAP customer tenants. An N+1 query pattern on the document–tag–category entity graph was issuing 500k DB round trips per minute at peak — a single JPQL `JOIN FETCH` annotation reduced it to 5k round trips and cut p99 latency from 800ms to 40ms without changing any business logic.

This module covers the N+1 problem in depth, Hibernate fetch strategies and projections, pagination correctness, HikariCP pool sizing using Little's Law, and R2DBC for reactive stacks.

---

## 1. The N+1 Problem — Mechanics and Detection

An N+1 occurs when you load N parent entities and then issue one query per parent to load its related collection.

```java
// BROKEN: N+1 — loads 100 orders, then issues 100 separate "SELECT * FROM line_items WHERE order_id=?"
List<Order> orders = orderRepository.findAll(); // 1 query
for (Order order : orders) {
    int count = order.getLineItems().size(); // triggers 1 lazy query per order = 100 queries
}
// Total: 101 queries for 100 orders
```

**Detection methods:**

1. **`spring.jpa.show-sql=true`** — logs every SQL statement. Useful in dev; too noisy in production.

2. **`datasource-proxy`** (via `net.ttddyy:datasource-proxy`) — wraps your DataSource and counts queries per request. The standard pattern for assertion in integration tests:

```java
// In a @SpringBootTest integration test, assert query count:
@Test
void loadOrdersShouldNotN1() {
    // datasource-proxy listener counts statements during this block
    // see net.ttddyy.dsproxy.asserts.ProxyTestDataSource usage
    List<Order> orders = orderRepository.findAllWithLineItems();
    // With N+1: 101 queries. With JOIN FETCH: 1 query.
    assertThat(queryCount).isLessThanOrEqualTo(2); // 1 for orders, 1 for items
}
```

3. **P6Spy** — JDBC-level query logger with parameterized query logging, duration, and stack traces.

4. **Hibernate Statistics:**

```java
Statistics stats = entityManagerFactory.unwrap(SessionFactory.class).getStatistics();
stats.setStatisticsEnabled(true);
// After the operation:
long queryCount = stats.getQueryExecutionCount();
long entityFetchCount = stats.getEntityFetchCount(); // number of lazy loads
```

---

## 2. Fetch Strategies — LAZY vs EAGER, EntityGraph, JOIN FETCH

**`FetchType.LAZY` (default for `@OneToMany`, `@ManyToMany`):** Collections are proxied; the actual query fires when you first touch `.size()`, `.iterator()`, or any method. Correct for most cases when you don't always need the collection.

**`FetchType.EAGER` on collections: avoid.** It issues a SQL JOIN for every query on the parent entity — even `findById` — whether you need the collection or not. It also breaks pagination (HQL `LIMIT/OFFSET` applied in-memory when a collection is eagerly joined with a row-multiplying JOIN).

**`@EntityGraph` — ad-hoc fetch plan:**

```java
@Repository
public interface OrderRepository extends JpaRepository<Order, Long> {

    // Fetch join: load orders AND their lineItems in a single SQL JOIN query
    @EntityGraph(attributePaths = {"lineItems"})
    List<Order> findAll();

    // Named entity graph (defined on the entity class)
    @EntityGraph("Order.withLineItemsAndProduct")
    Optional<Order> findById(Long id);
}
```

**JPQL `JOIN FETCH` — same result, explicit syntax:**

```java
@Query("SELECT DISTINCT o FROM Order o JOIN FETCH o.lineItems WHERE o.customerId = :customerId")
List<Order> findByCustomerIdWithLineItems(@Param("customerId") Long customerId);
```

The `DISTINCT` is required: without it, Hibernate returns N rows for an order with N line items, creating duplicate Order objects in the result list (a Cartesian product artefact).

**Named entity graph on the entity:**

```java
@Entity
@NamedEntityGraph(
        name = "Order.withLineItemsAndProduct",
        attributeNodes = {
                @NamedAttributeNode(value = "lineItems", subgraph = "lineItems.product")
        },
        subgraphs = {
                @NamedSubgraph(name = "lineItems.product",
                        attributeNodes = @NamedAttributeNode("product"))
        }
)
public class Order {
    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    private Long customerId;

    @OneToMany(mappedBy = "order", cascade = CascadeType.ALL, fetch = FetchType.LAZY)
    private List<LineItem> lineItems = new ArrayList<>();
}
```

---

## 3. Projections — Reading Less Than the Full Entity

Loading a full entity when you only need 3 of 20 fields wastes DB bandwidth and Hibernate first-level cache entries. Projections let you fetch exactly what a query consumer needs.

**Interface projection (Spring Data):**

```java
// Spring Data generates a proxy implementing this interface
public interface OrderSummary {
    Long getId();
    Long getCustomerId();
    String getStatus();
    // Derived field via SpEL — computed from multiple columns
    @Value("#{target.totalCents / 100.0}")
    Double getTotalAmount();
}

@Repository
public interface OrderRepository extends JpaRepository<Order, Long> {
    List<OrderSummary> findByStatus(String status); // Spring Data auto-maps
}
```

**DTO (class-based) projection with constructor expression:**

```java
// Not an entity — just a plain record
public record OrderDto(Long id, Long customerId, String status) {}

@Repository
public interface OrderRepository extends JpaRepository<Order, Long> {
    @Query("SELECT new com.example.orders.OrderDto(o.id, o.customerId, o.status) " +
            "FROM Order o WHERE o.customerId = :customerId")
    List<OrderDto> findSummaryByCustomerId(@Param("customerId") Long customerId);
}
```

DTO projections are faster than interface projections because they go directly to a constructor — no proxy overhead, no Hibernate first-level cache entry.

---

## 4. Pagination Correctness

**`Page<T>` vs `Slice<T>`:**
- `Page<T>` issues a `COUNT(*)` query to populate `getTotalElements()` and `getTotalPages()`. Expensive on large tables.
- `Slice<T>` only knows if there is a next page (by fetching `pageSize + 1` rows). No count query. Prefer for infinite scroll / cursor-based UIs.

**The join + pagination problem:**

```java
// BROKEN: Hibernate issues SELECT with LIMIT/OFFSET in Java, not SQL
// because JOIN FETCH with @OneToMany creates row duplication
@Query("SELECT DISTINCT o FROM Order o JOIN FETCH o.lineItems")
Page<Order> findAllWithLineItems(Pageable pageable);
// Hibernate WARNING: HHH90003004: firstResult/maxResults specified with collection fetch
// It fetches ALL rows and applies pagination in memory — catastrophic on large tables
```

Fix: use a two-query pattern or `countQuery`:

```java
@Query(value = "SELECT o FROM Order o JOIN FETCH o.lineItems",
       countQuery = "SELECT COUNT(DISTINCT o) FROM Order o")
Page<Order> findAllWithLineItems(Pageable pageable);
// countQuery avoids the JOIN; pagination is applied to the outer query
```

Or use the EntityGraph approach with a separate count query. For large datasets, consider keyset (cursor) pagination over offset pagination — `WHERE o.id > :lastSeenId ORDER BY o.id LIMIT 20` does not degrade with offset size.

**Read-only hints:**

```java
@QueryHints(@QueryHint(name = org.hibernate.jpa.HibernateHints.HINT_READ_ONLY, value = "true"))
@EntityGraph(attributePaths = {"lineItems"})
List<Order> findByCustomerId(Long customerId);
// Sets Hibernate entity to read-only: no dirty-checking, no first-level cache write-back
```

---

## 5. HikariCP Pool Sizing

The default `maximumPoolSize` is **10**. That is too low for most production services and too high for some.

**Little's Law:** At steady state, `L = λ × W` where:
- `L` = average number of items in the system (pool size)
- `λ` = arrival rate (DB queries per second)
- `W` = average service time (DB query latency)

For pool sizing: `pool_size = QPS × avg_query_latency_seconds`

**Example:** 500 QPS, avg query time 20ms → `pool_size = 500 × 0.020 = 10`. That is tight. Add 20% headroom → `maximumPoolSize = 12`.

**Wooldridge formula (from PostgreSQL wiki):** `pool_size = (num_cores * 2) + num_spindles`. For a 4-vCPU PostgreSQL instance with SSD (1 effective spindle): `pool_size = (4 × 2) + 1 = 9`. Add headroom: 10–12.

**Key HikariCP properties:**

```yaml
spring:
  datasource:
    hikari:
      maximum-pool-size: 20          # hard upper limit; don't set > DB max_connections / services
      minimum-idle: 5                # pre-warmed connections
      connection-timeout: 3000       # ms to wait for a connection; throw after this
      idle-timeout: 600000           # ms before idle connection is removed (10 min)
      max-lifetime: 1800000          # ms before connection is closed and replaced (30 min)
      keepalive-time: 60000          # ms between keepalive pings to prevent firewall drops
      pool-name: HikariPool-Orders
      # PostgreSQL-specific: set application_name for pg_stat_activity
      connection-init-sql: "SET application_name = 'orders-service'"
```

**HikariCP metrics exposed via Micrometer:** `hikaricp_connections_active`, `hikaricp_connections_idle`, `hikaricp_connections_pending` (threads waiting for a connection — alert on this > 0 for > 5s).

---

## 6. R2DBC — Reactive Database Access

R2DBC provides non-blocking DB drivers. Use it with WebFlux; do not mix with JPA/Hibernate (JPA is inherently blocking).

```java
// With Spring Data R2DBC:
@Repository
public interface ReactiveOrderRepository extends ReactiveCrudRepository<Order, Long> {
    Flux<Order> findByCustomerId(Long customerId);

    @Query("SELECT o.id, o.customer_id, o.status, " +
            "       SUM(li.price_cents) AS total_cents " +
            "FROM orders o " +
            "JOIN line_items li ON li.order_id = o.id " +
            "WHERE o.customer_id = :customerId " +
            "GROUP BY o.id, o.customer_id, o.status")
    Flux<OrderSummaryRow> findSummaryByCustomerId(Long customerId);
}
```

R2DBC does not have an ORM layer. No lazy loading, no dirty checking, no `@OneToMany`. You write explicit SQL for joins. This is a feature, not a bug — the N+1 problem cannot silently emerge.

---

## Code Snippet 1 — Repository with EntityGraph, JOIN FETCH, and DTO Projection

```java
package com.example.orders;

import jakarta.persistence.NamedAttributeNode;
import jakarta.persistence.NamedEntityGraph;
import org.springframework.data.domain.Page;
import org.springframework.data.domain.Pageable;
import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import org.springframework.data.jpa.repository.QueryHints;
import org.springframework.data.repository.query.Param;
import org.springframework.stereotype.Repository;

import java.util.List;
import java.util.Optional;

@Repository
public interface OrderRepository extends JpaRepository<Order, Long> {

    // EntityGraph: Spring Data issues one JOIN query instead of N+1
    @EntityGraph(attributePaths = {"lineItems"})
    List<Order> findByCustomerId(@Param("customerId") Long customerId);

    // JPQL JOIN FETCH with DISTINCT to avoid duplicate Order objects
    @Query("SELECT DISTINCT o FROM Order o JOIN FETCH o.lineItems WHERE o.id = :id")
    Optional<Order> findByIdWithLineItems(@Param("id") Long id);

    // DTO projection — no entity, no first-level cache, no dirty-checking overhead
    @Query("SELECT new com.example.orders.OrderSummaryDto(o.id, o.customerId, o.status) " +
            "FROM Order o WHERE o.status = :status")
    List<OrderSummaryDto> findSummariesByStatus(@Param("status") String status);

    // Paginated with explicit countQuery to avoid in-memory pagination
    @Query(value = "SELECT DISTINCT o FROM Order o JOIN FETCH o.lineItems WHERE o.customerId = :customerId",
            countQuery = "SELECT COUNT(DISTINCT o) FROM Order o WHERE o.customerId = :customerId")
    Page<Order> findByCustomerIdPaginated(@Param("customerId") Long customerId, Pageable pageable);
}
```

---

## Code Snippet 2 — HikariCP with Metrics Registration

```java
package com.example.orders;

import com.zaxxer.hikari.HikariConfig;
import com.zaxxer.hikari.HikariDataSource;
import io.micrometer.core.instrument.MeterRegistry;
import org.springframework.beans.factory.annotation.Value;
import org.springframework.context.annotation.Bean;
import org.springframework.context.annotation.Configuration;

import javax.sql.DataSource;

@Configuration
public class DataSourceConfig {

    @Bean
    public DataSource hikariDataSource(
            @Value("${spring.datasource.url}") String jdbcUrl,
            @Value("${spring.datasource.username}") String username,
            @Value("${spring.datasource.password}") String password,
            MeterRegistry meterRegistry) {

        HikariConfig config = new HikariConfig();
        config.setJdbcUrl(jdbcUrl);
        config.setUsername(username);
        config.setPassword(password);
        config.setPoolName("HikariPool-Orders");

        // Sizing: based on Little's Law for 300 QPS @ 25ms avg query time
        // L = 300 * 0.025 = 7.5; add 50% headroom = 12
        config.setMaximumPoolSize(12);
        config.setMinimumIdle(4);

        // Timeouts
        config.setConnectionTimeout(3_000);     // 3s to get a connection
        config.setIdleTimeout(600_000);          // 10 min idle before removal
        config.setMaxLifetime(1_800_000);        // 30 min connection lifetime

        // Keepalive prevents firewall drops on long-idle connections
        config.setKeepaliveTime(60_000);

        // PostgreSQL-specific: visible in pg_stat_activity for ops diagnosis
        config.setConnectionInitSql("SET application_name = 'orders-service'");

        HikariDataSource dataSource = new HikariDataSource(config);

        // Register HikariCP metrics with Micrometer
        // exposes: hikaricp_connections_active, _idle, _pending, _max, _min
        dataSource.setMetricRegistry(meterRegistry);

        return dataSource;
    }
}
```

---

## Debugging

| Symptom | Likely cause | Fix |
|---|---|---|
| Many `SELECT * FROM line_items WHERE order_id=?` logs for one request | N+1 lazy load | Add `@EntityGraph(attributePaths={"lineItems"})` to the repository method |
| `WARN: firstResult/maxResults specified with collection fetch` | JOIN FETCH + Pageable — pagination in-memory | Add explicit `countQuery`; or use `@EntityGraph` and avoid JOIN FETCH with pagination |
| `HikariPool-1 - Connection is not available, request timed out after 3000ms` | Pool exhausted — too many concurrent queries or too-small pool | Check `hikaricp_connections_pending` metric; increase `maximumPoolSize` after verifying DB capacity |
| Hibernate generates 20 column UPDATE for a 2-field change | Dirty checking tracks all fields; `@DynamicUpdate` missing | Add `@DynamicUpdate` to the entity; Hibernate will generate `UPDATE SET col1=? WHERE id=?` only for changed fields |
| `org.hibernate.LazyInitializationException: could not initialize proxy - no Session` | Accessing lazy collection outside a transaction | Ensure `@Transactional` on the service method, or use `@EntityGraph` to fetch eagerly for that call |
| Pagination `Page.getTotalElements()` returns millions unexpectedly | No `countQuery` override; count query joins collections and counts rows not entities | Add `countQuery = "SELECT COUNT(DISTINCT o) FROM Order o WHERE ..."` |
| Slow read endpoints even with correct fetch strategy | Full entity loaded when only 3 columns needed | Switch to DTO projection with `@Query("SELECT new ...")` |

---

## Checkpoint

1. **What is N+1 and why does `FetchType.LAZY` cause it?**
   > Loading N parents and issuing 1 query per parent for its collection = N+1 queries. `LAZY` defers collection loading until first access, causing one query per parent when iterating.

2. **What does `DISTINCT` do in `SELECT DISTINCT o FROM Order o JOIN FETCH o.lineItems`?**
   > Prevents the Cartesian product: an Order with 5 LineItems produces 5 result rows from the JOIN; `DISTINCT` collapses them back to 1 Order. Without it, you get 5 duplicate Order references in the list.

3. **Why should you not use `FetchType.EAGER` on `@OneToMany` collections?**
   > It JOINs the collection for every query on the parent — including `findById` — whether the collection is needed or not. It also breaks Hibernate pagination (causes in-memory limiting).

4. **What is the difference between `Page<T>` and `Slice<T>`?**
   > `Page<T>` issues a `COUNT(*)` query to get total page count. `Slice<T>` fetches `pageSize + 1` rows and only tells you if there is a next page. Use `Slice` for infinite scroll when total count is unnecessary.

5. **Apply Little's Law: 400 QPS, average query time 50ms. What pool size is needed?**
   > `L = 400 × 0.050 = 20`. Add headroom: `maximumPoolSize = 24`. Verify the DB can support 24 connections from this service (check `max_connections` and total services).

6. **What metric indicates HikariCP is undersized and connections are waiting?**
   > `hikaricp_connections_pending` > 0 for sustained periods. This means threads are blocked waiting for a connection. Alert threshold: > 0 for more than 5 seconds.

7. **Why can't you use `@Transactional(readOnly=true)` with a WebFlux R2DBC repository?**
   > R2DBC is non-blocking and uses a reactive transaction model (`@Transactional` from `org.springframework.transaction.reactive`). The servlet-side JPA `@Transactional` annotation applies to blocking `EntityManager`-based access only. Use `TransactionalOperator` or `@Transactional` from the reactive package.

8. **What does `@QueryHints(@QueryHint(name = HINT_READ_ONLY, value = "true"))` do?**
   > Tells Hibernate to load entities in read-only mode: no dirty checking, no first-level cache write-back, no flush before query execution. Reduces overhead on read-heavy endpoints.

➡ Next: **Resilience and Boundaries** — Resilience4j circuit breakers, bulkheads, and graceful shutdown for services that depend on flaky downstream APIs.
