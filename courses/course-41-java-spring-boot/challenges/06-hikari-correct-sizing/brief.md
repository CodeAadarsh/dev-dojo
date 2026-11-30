# HikariCP Correct Sizing

A SAP S/4HANA Cloud Procurement service started seeing `HikariPool-1 - Connection is not available, request timed out` under peak load. The `maximumPoolSize` is set to `100`. The PostgreSQL DBA reports the DB server is spending 40% of CPU on connection overhead — not on query execution. The service is not under unusual load; this is normal peak traffic.

The team asks: **what should `maximumPoolSize` actually be?**

## Workload specification

| Parameter | Value |
|-----------|-------|
| Container size | 8 vCPU |
| Peak request rate | 500 requests/second |
| DB calls per request | 1 (one SELECT per request) |
| Average DB query latency | 20 ms (p99 measured at the JDBC driver) |
| DB server storage | PostgreSQL, 4-spindle SSD array |
| Current pool size | 100 (too high — causing the problem) |

The formulas to apply are in `~/.kube-dojo-work/course-41/06-hikari-correct-sizing/formulas.md`.

## Mission

1. Read `workload.md` and `formulas.md` from the work directory
2. Compute the correct `maximumPoolSize` using Little's Law, then verify against the Wooldridge ceiling
3. Submit your answer:

```bash
cd ~/.kube-dojo-work/course-41/06-hikari-correct-sizing
./submit-answer.sh <your_number>
```

A correct answer (within the acceptable tolerance range) reveals the flag.

## Why 100 is wrong

Having 100 connections when you only need ~10 means:
- PostgreSQL maintains 100 TCP connections, each consuming ~5MB of server memory and a process/thread on the DB side
- When a burst of requests arrives, all 100 connections compete for DB CPU — context switching overhead dominates
- The `connectionTimeout` (default 30s) means requests queue for 30 seconds before failing — hiding the real problem

The correct size is small enough that every connection is active most of the time, not parked waiting.

## Verify

```bash
bash courses/course-41-java-spring-boot/challenges/06-hikari-correct-sizing/setup.sh
cd ~/.kube-dojo-work/course-41/06-hikari-correct-sizing
./submit-answer.sh <number>
```
