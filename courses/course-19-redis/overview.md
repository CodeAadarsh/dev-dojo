# Redis: Internals & Practice — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 16–22 h  
> **Prerequisites:** Basic data structures, Docker (challenges spin up a local Redis), redis-cli  
> **Topics:** redis, caching, data-structures, persistence, cluster, streams

---

## About This Course

Redis under the hood and in practice: the single-threaded event loop, data-structure encodings (listpack/ziplist/hashtable/skiplist/intset), RDB vs AOF persistence, memory management & eviction policies, key expiration, replication & Sentinel, Cluster & hash slots, pub/sub & Streams, transactions (MULTI/WATCH) & Lua scripting, pipelining — each paired with hands-on patterns (caching, rate limiting, distributed locks, leaderboards, queues) against a local Redis.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Redis Architecture & the Event Loop

> **Module 01 · Course 19** — Redis is deceptively simple from the outside: send a command, get a result in microseconds. What makes that possible — and what can shatter it — lives in the single-threaded event loop and the RESP wire protocol. This module goes below the CLI and into the server internals.

### Module 02: Data Types & Encodings

> **Module 02 · Course 19** — Redis stores every value twice: once as the logical type you see from the client (string, list, hash…) and once as an internal encoding chosen to minimize memory at the current size. When that encoding promotes, your memory budget may jump by 10×. This module makes that transparent.

### Module 03: Persistence: RDB & AOF

> **Module 03 · Course 19** — Redis is an in-memory database. Without persistence, a restart is a blank slate. With it, the question is: how much data are you willing to lose in the worst case, and how much CPU and I/O cost are you willing to pay to reduce that window? This module makes the tradeoff concrete.

### Module 04: Memory & Eviction

> **Module 04 · Course 19** — Redis lives in memory. When memory fills up, one of three things happens: the server rejects writes, it silently deletes keys you thought were safe, or it deletes exactly the keys you wanted deleted. Which outcome you get depends entirely on how you've configured `maxmemory` and the eviction policy — and most production incidents happen because nobody thought carefully about this configuration.

### Module 05: Replication, Sentinel & Cluster

> **Module 05 · Course 19** — A single Redis node is a single point of failure with a memory ceiling of one machine. This module covers everything that happens once you add more nodes: async replication, Sentinel-managed failover, and the horizontally scaled Cluster mode. The goal is not to recite flags — it is to understand the failure modes well enough that you can debug them under pressure.

### Module 06: Pub/Sub & Streams

> **Module 06 · Course 19** — Redis has two messaging primitives that look similar but serve completely different contracts. Pub/Sub is fire-and-forget: if no subscriber is connected when you publish, the message is gone. Streams are a persistent, consumer-group-aware log — closer to Kafka than to a message bus. Knowing which to reach for (and why) is the practical skill this module builds.

### Module 07: Transactions, Scripting & Patterns

> **Module 07 · Course 19** — Redis is single-threaded. That's both its constraint and its superpower: if you can get your read-modify-write into a single, atomic operation, no other client can interleave. This module covers the three mechanisms that give you atomicity — MULTI/EXEC, Lua scripting, and pipelining — and then applies them to the six canonical patterns you'll encounter in almost every production backend.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Leaderboard with a Sorted Set | Medium | verifier | 25 min | 20 pts |
| 2 | Fixed-Window Rate Limiter | Hard | verifier | 40 min | 25 pts |
| 3 | Distributed Lock with Lua Release | Hard | verifier | 45 min | 30 pts |
| 4 | Streams & Consumer Groups | Hard | verifier | 40 min | 30 pts |
| 5 | Cache-Aside Pattern | Medium | verifier | 25 min | 20 pts |
| 6 | Eviction Policy & AOF Persistence | Medium | verifier | 25 min | 20 pts |

### Challenge Objectives

**1. Leaderboard with a Sorted Set:** Model a game leaderboard with a Redis ZSET: populate five player scores with ZADD, retrieve the top-N ranking with ZREVRANGE, and look up a specific player's 0-indexed rank with ZREVRANK.
**2. Fixed-Window Rate Limiter:** Implement a fixed-window rate limiter using INCR + EXPIRE NX: allow exactly 5 requests per 60-second window per user, then block, and prove the limiter passes exactly 5 then blocks on request 6 and 7.
**3. Distributed Lock with Lua Release:** Implement a safe distributed lock: acquire with SET key token NX PX ttl, release with a Lua script that deletes the key only when the caller's token matches, preventing one holder from inadvertently releasing another's lock.
**4. Streams & Consumer Groups:** Build a producer/consumer pipeline using Redis Streams: create a consumer group, consume events with XREADGROUP, and XACK processed entries — leaving exactly one unacknowledged in the PEL.
**5. Cache-Aside Pattern:** Implement the cache-aside pattern against a Redis-backed source of truth: detect a cache miss, populate the cache with a TTL, and demonstrate a subsequent cache hit.
**6. Eviction Policy & AOF Persistence:** Configure the running Redis instance as a bounded cache: set a maxmemory ceiling, select the allkeys-lru eviction policy, and enable AOF persistence — all via CONFIG SET without restarting.

---

## Suggested Learning Order

```
Module 1: Redis Architecture & the Event Loop
  ↓
Module 2: Data Types & Encodings
  ↓
Module 3: Persistence: RDB & AOF
  ↓
Module 4: Memory & Eviction
  ↓
Module 5: Replication, Sentinel & Cluster
  ↓
Module 6: Pub/Sub & Streams
  ↓
Module 7: Transactions, Scripting & Patterns
  ↓
Challenge 1: Leaderboard with a Sorted Set
  ↓
Challenge 2: Fixed-Window Rate Limiter
  ↓
Challenge 3: Distributed Lock with Lua Release
  ↓
Challenge 4: Streams & Consumer Groups
  ↓
Challenge 5: Cache-Aside Pattern
  ↓
Challenge 6: Eviction Policy & AOF Persistence
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
