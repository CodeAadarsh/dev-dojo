# Solution — HikariCP Correct Sizing

## Step 1: Little's Law

```
N = λ × W
N = 500 req/s × 0.020 s
N = 10 connections
```

Ten connections can sustain 500 requests/second when each request uses one connection for exactly 20ms. Any fewer and connections become the bottleneck. Any more and connections sit idle between requests, wasting DB-side resources.

## Step 2: Wooldridge ceiling

```
pool_size = (core_count × 2) + effective_spindle_count
pool_size = (8 × 2) + 4
pool_size = 20
```

For an SSD RAID array, `effective_spindle_count` is the actual spindle count (4 here). For NVMe SSDs, use 1. For cloud managed Postgres (Aurora, Cloud SQL), use the vCPU count of the DB instance.

The Wooldridge result of 20 is the **ceiling** — beyond 20 connections, adding more hurts throughput because DB context switching overhead exceeds the parallelism benefit.

## Step 3: Final size

```
Little's Law result:         10
20% burst headroom:         +2
Subtotal:                   12
Wooldridge ceiling:         20
Final: min(12, 20) =        12
```

**`maximumPoolSize=12`** is the correct value. Acceptable range: 10–14.

## Why 100 caused the problem

With `maximumPoolSize=100`:
- 100 connections multiplied by 20ms average hold time = pool handles 5,000 req/s capacity
- But only 500 req/s arrive → average utilisation = 10%
- PostgreSQL maintains 100 open connections even though 90% are idle at any moment
- Each PostgreSQL connection is a separate process (~5MB resident memory on the server)
- When a sudden burst arrives (e.g. 2× traffic for 5 seconds), all 100 connections become active simultaneously, saturating the DB server's context-switch capacity

The timeout errors occurred not from pool exhaustion (there were plenty of connections) but from the DB server being overwhelmed by connection overhead on burst traffic. The fix is a correctly-sized pool where every connection is busy most of the time.

## application.properties

```properties
spring.datasource.hikari.maximum-pool-size=12
spring.datasource.hikari.minimum-idle=5
spring.datasource.hikari.connection-timeout=5000
spring.datasource.hikari.idle-timeout=300000
spring.datasource.hikari.max-lifetime=600000
```

Set `minimum-idle` to 50–60% of `maximum-pool-size` so the pool is not drained cold on burst while also not maintaining all 12 connections permanently when traffic is low.

## Monitor the pool

HikariCP exposes Micrometer metrics automatically when `micrometer-core` is on the classpath:

```
hikaricp_connections_active        # currently in use
hikaricp_connections_idle          # waiting in pool
hikaricp_connections_pending       # waiting for a connection
hikaricp_connections_timeout_total # acquisitions that exceeded connectionTimeout
```

Alert on `hikaricp_connections_pending > 0` for more than 5 seconds — that is the first sign the pool is undersized for current load.
