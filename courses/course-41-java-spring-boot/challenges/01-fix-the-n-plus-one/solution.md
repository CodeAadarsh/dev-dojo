# Solution — Fix the N+1 Query

The root cause: `orderRepository.findAll()` fetches orders, then accessing `order.getLineItems()` triggers one additional `SELECT * FROM line_items WHERE order_id = ?` per order. For 100 orders that is 101 database round trips.

## Option A: `@EntityGraph` on overridden `findAll()`

```java
package com.dojo.orders;

import org.springframework.data.jpa.repository.EntityGraph;
import org.springframework.data.jpa.repository.JpaRepository;
import java.util.List;

public interface OrderRepository extends JpaRepository<Order, Long> {

    @EntityGraph(attributePaths = {"lineItems"})
    @Override
    List<Order> findAll();
}
```

Hibernate generates one `SELECT o.*, l.* FROM orders o LEFT JOIN line_items l ON l.order_id = o.id`. The result set has duplicate order rows that Hibernate deduplicates using the first-level cache, producing the correct `List<Order>` where each order has its `lineItems` pre-populated.

## Option B: JPQL `JOIN FETCH`

```java
package com.dojo.orders;

import org.springframework.data.jpa.repository.JpaRepository;
import org.springframework.data.jpa.repository.Query;
import java.util.List;

public interface OrderRepository extends JpaRepository<Order, Long> {

    @Query("SELECT DISTINCT o FROM Order o JOIN FETCH o.lineItems")
    List<Order> findAllWithLineItems();
}
```

The `DISTINCT` keyword in JPQL tells Hibernate to deduplicate at the object level (not at SQL level — Hibernate strips it from the actual SQL when using `@QueryHints(value = @QueryHint(name = HINT_PASS_DISTINCT_THROUGH, value = "false"))`).

Update the controller to call `findAllWithLineItems()` instead of `findAll()`.

## Why `@EntityGraph` is preferred for `findAll()`

`@EntityGraph` on `@Override findAll()` means every call to `findAll()` uses the fetch plan — no risk of forgetting to call the specialized method. It also composes cleanly with `Pageable` (though fetch joins + pagination require `@QueryHints` to avoid the in-memory pagination warning Hibernate emits).

## Pagination warning

If you add `Pageable` to a `JOIN FETCH` query, Hibernate will warn:
```
HHH90003004: firstResult/maxResults specified with collection fetch; applying in memory
```
This means Hibernate fetches all rows and paginates in Java — catastrophic for large datasets. The fix is to use a two-query approach: a `countQuery` + `@EntityGraph` on a paginated `findAll(Pageable)` without fetch join.

## Attacker's view

An N+1 on a read-only public endpoint is also an amplification denial-of-service vector: 1 request → 1001 DB queries. Rate limiting alone does not protect the database layer. Fix the query first; add rate limiting as a second line of defense.
