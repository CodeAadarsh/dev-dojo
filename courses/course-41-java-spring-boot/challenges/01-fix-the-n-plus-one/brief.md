# Fix the N+1 Query

> **Ticket from the DBA team at SAP Document Management Service:** *"Our slow-query monitor is showing 500,000+ SELECT statements per minute against the `line_items` table. Traced it to the `/orders` endpoint. Each call to `findAll()` fetches N orders then fires N additional queries to load line items for each one. At 100 orders/request × 5000 req/min that is 500k round trips. The endpoint itself takes 1.4 seconds. It should take 40ms."*

The N+1 problem is one of the most common and costly JPA mistakes in production. The root cause is the combination of `FetchType.LAZY` on a collection and code that iterates over the collection outside the original query — causing Hibernate to issue one SQL per parent row to load the children.

## The Problem

Hibernate generates this SQL for `findAll()`:

```sql
SELECT * FROM orders;                          -- 1 query
SELECT * FROM line_items WHERE order_id = 1;   -- N queries, one per order
SELECT * FROM line_items WHERE order_id = 2;
SELECT * FROM line_items WHERE order_id = 3;
-- ... for every order returned
```

For 100 orders, that is **101 queries**. For 10,000 orders, it is **10,001 queries**. Each is a full network round-trip to the database.

## Context

`setup.sh` plants a Spring Boot + H2 project at `~/.kube-dojo-work/course-41/01-fix-the-n-plus-one/`:

```
src/main/java/com/dojo/orders/
├── OrdersApplication.java
├── Order.java          # @OneToMany(fetch = FetchType.LAZY) List<LineItem>
├── LineItem.java       # @ManyToOne Order order
├── OrderRepository.java  ← fix is here
└── OrderController.java  # GET /orders — triggers N+1
src/main/resources/
├── application.properties
└── data.sql            # seeds 5 orders × 3 line items
```

## Mission

The verifier counts the number of SQL queries issued during a single `GET /orders` call using `datasource-proxy`. Your fix must bring the query count to **≤ 3** (ideally 2: one for orders, one for line items).

| Condition | Allowed? |
|-----------|----------|
| Query count ≤ 3 for 5 orders with 3 line items | Required |
| Response body contains all 5 orders with their line items | Required |
| Application starts and `/orders` returns HTTP 200 | Required |

Two valid approaches:

**Option A — `@EntityGraph`** in `OrderRepository`: override `findAll()` with `@EntityGraph(attributePaths = {"lineItems"})`. Hibernate will LEFT JOIN FETCH the association in a single query.

**Option B — JPQL JOIN FETCH** via `@Query("SELECT o FROM Order o JOIN FETCH o.lineItems")`. Explicit and readable; no annotation magic.

Pick one. The verifier does not care which you use — only that the query count drops.

## Why It Matters

`FetchType.LAZY` is the right default: you do not want Hibernate eagerly loading a 500-row collection every time you load a parent entity for an unrelated operation. The issue is not `LAZY` — it is loading the collection in a loop without telling Hibernate to batch it. `@EntityGraph` and `JOIN FETCH` both push the join into the original query so there is exactly one round-trip for the entire association.

> **War story.** A SAP BTP service serving document metadata responses was spending 92% of its DB time on `line_items`-equivalent queries. `show_sql=true` revealed 487 queries for a single API call. Adding `@EntityGraph` on the repository method cut DB time by 89% and reduced p99 latency from 1.4s to 160ms. No index change, no DB tuning — just one annotation.

## Setup

```bash
bash courses/course-41-java-spring-boot/challenges/01-fix-the-n-plus-one/setup.sh
cd ~/.kube-dojo-work/course-41/01-fix-the-n-plus-one
mvn -q package -DskipTests   # verify it compiles
```

Enable SQL logging to see the N+1 live:

```bash
mvn spring-boot:run &
sleep 8
curl -s http://localhost:8080/orders | python3 -m json.tool
# watch the terminal — count the SELECT statements
```

## Verify

```bash
bash courses/course-41-java-spring-boot/challenges/01-fix-the-n-plus-one/verify.sh
```

All checks green → flag printed.
