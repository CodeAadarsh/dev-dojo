# Module 5 — Capacity Planning for Interviews

## Why This Module Matters

Back-of-envelope capacity math is a first-round filter at Uber, Atlassian, and Microsoft. You will be handed a whiteboard question like "design storage for Uber's location service" and expected to produce numbers, not vague answers. Practice until the numbers come reflexively.

---

## The Back-of-Envelope Method

**Step 1: Establish base metrics**
- DAU (Daily Active Users): given or estimated from known services
- Request rate: DAU × avg requests per user per day / 86,400 seconds
- Write ratio vs. read ratio: typically 1:10 for read-heavy systems, 1:1 for event streams
- Peak multiplier: peak traffic is typically 2–3× average traffic

**Step 2: Compute storage per unit**
- Size of one record (bytes)
- Retention period (days)
- Total records = write_rate × retention_seconds

**Step 3: Scale up with safety margins**
- Replication factor: 3× for typical distributed storage
- Compression: 0.3–0.5× (depending on data type)
- Index overhead: 1.3× for typical databases
- Growth headroom: 2× for 2-year planning horizon

---

## Numbers to Memorize

| Metric | Value |
|--------|-------|
| Seconds per day | 86,400 (≈ 100K) |
| Seconds per year | 31.5M |
| 1 million bytes | 1 MB |
| 1 billion bytes | 1 GB |
| 1 trillion bytes | 1 TB |
| 1 quadrillion bytes | 1 PB |
| 1 KB × 1M requests | 1 GB |
| 1 KB × 1B requests | 1 TB |
| Average web page | 2 MB |
| Average compressed log line | 100–200 bytes |
| UUID/ID | 16 bytes |
| Lat/long pair | 16 bytes (2 × 8-byte doubles) |
| Timestamp (epoch ms) | 8 bytes |
| SHA-256 hash | 32 bytes |

**Traffic estimation shortcuts:**
- Twitter at scale: ~300K RPS
- Google Search: ~40K RPS
- WhatsApp messages: ~100K/second
- Uber location pings: ~1M/second (from millions of drivers + riders)

---

## Worked Example 1: Location Service (Uber)

**Problem:** Store GPS location pings for Uber's driver fleet. 5M active drivers globally, each pinging every 4 seconds. Retain the last 24 hours for dispatch.

**Step 1: Write rate**
```
drivers = 5,000,000
ping_interval = 4 seconds
write_rate = 5,000,000 / 4 = 1,250,000 pings/second = 1.25M RPS
```

**Step 2: Record size**
```
driver_id:   8 bytes (int64)
lat:         8 bytes (double)
lon:         8 bytes (double)
timestamp:   8 bytes (epoch ms)
heading:     2 bytes (int16, degrees 0-359)
speed:       4 bytes (float32, m/s)
─────────────
total:       38 bytes/record ≈ 40 bytes
```

**Step 3: Storage for 24 hours**
```
records_per_day = 1,250,000 × 86,400 = 108 billion records
raw_storage = 108B × 40 bytes = 4.32 TB/day
compressed (3:1) = 1.44 TB/day
replicated (3×) = 4.32 TB of disk capacity needed
```

**Step 4: Throughput**
```
write_throughput = 1.25M × 40 bytes = 50 MB/s raw
                 ≈ 17 MB/s after 3:1 compression
read_throughput: dispatch reads last-known position (not all history)
```

**Conclusion:** A 3-node Cassandra cluster with SSDs, each node handling ~17 MB/s write and ~100 GB/day ingest. Total disk: 4.32 TB retained at any time, plus 2× headroom = 9 TB provisioned capacity.

---

## Worked Example 2: Log Storage (SAP/Grafana Scale)

**Problem:** 100M users, each generating 50 events/day. Log each event as a 200-byte structured log. Retain 90 days.

**Step 1: Daily volume**
```
events_per_day = 100M × 50 = 5B events/day
raw_per_day = 5B × 200 bytes = 1 TB/day
```

**Step 2: Retention window**
```
raw_total = 1 TB/day × 90 days = 90 TB
compressed (5:1 for structured logs) = 18 TB
replicated (3×) = 54 TB
```

**Step 3: Ingest rate**
```
ingest_rate = 1 TB / 86,400 s ≈ 11.6 MB/s
peak (3× multiplier) = 35 MB/s
```

**Conclusion:** 54 TB of object storage (Loki, S3-compatible), 3-node ingest cluster at 35 MB/s peak. Add 20% headroom → 65 TB provisioned.

This is exactly the kind of math expected for Grafana Labs interviews (Loki architecture) and SAP's logging infrastructure.

---

## Worked Example 3: Payment Event Store (Razorpay/PhonePe)

**Problem:** 10M transactions/day. Each transaction has 5 state transitions (initiated, authenticated, routed, settled, reconciled). Store all events for 7 years (RBI compliance).

**Step 1: Event rate**
```
transactions/day = 10M
events/day = 10M × 5 = 50M events/day
events/second = 50M / 86,400 ≈ 580/s
peak (5× for payment windows) = 2,900/s
```

**Step 2: Event size**
```
transaction_id: 16 bytes (UUID)
event_type:      4 bytes (enum)
amount_paise:    8 bytes (int64)
timestamp:       8 bytes
metadata:       64 bytes (merchant, gateway, etc.)
─────────────
total:          100 bytes/event
```

**Step 3: 7-year storage**
```
events_total = 50M × 365 × 7 = 127.75 billion events
raw_storage = 127.75B × 100 bytes = 12.775 TB
compressed (5:1) = 2.56 TB
replicated (3×) = 7.67 TB
with index overhead (1.5×) = 11.5 TB
with 2× growth headroom = 23 TB
```

**Conclusion:** 23 TB of durable storage over 7 years. At Razorpay's current scale, this is comfortably on a managed PostgreSQL cluster with partitioning by month + cold storage to S3 for years 2–7.

---

## N+1 Redundancy and Peak Load Factor

**N+1 redundancy:** If your system requires N nodes to handle peak load, provision N+1. The +1 handles a node failure without degradation during the busiest period.

Do not confuse N+1 redundancy with 2N (full active-active) redundancy. N+1 is cheaper but only handles single-node failure. 2N is required for AZ-level failure tolerance.

**Peak load factor:**
Traffic is not flat. Use:
- 2× average for typical B2C services
- 3× for services with clear daily patterns (ride-sharing peaks at commute)
- 5× for payment services during festivals/sales (Diwali, Black Friday)

Always size storage at 2× the calculated peak, and compute at 1.5× peak (you can burst compute but not storage).

**Database sharding thresholds:**
Typical production triggers for introducing sharding:
- Table row count: >500M rows on a single shard (PostgreSQL) → consider partitioning or sharding
- Write throughput: >10K writes/second on a single primary → consider sharding
- Table size: >500 GB on a single node → impacts vacuum, index rebuild, backup time
- Replication lag: >5 seconds on a replica → primary is overloaded

For Uber-scale (100M+ rides/month): consistent hash sharding on driver_id or trip_id. Each shard handles ~5M rides.

---

## Common Interview Questions — Module 5

**Q: How do you estimate storage for 100M users generating 50 events/day, retained 90 days?**
A: Walk through the math from Example 2 above. Key numbers: 5B events/day, 1 TB/day raw, 90 TB raw for 90 days, 18 TB compressed (5:1 for structured logs), 54 TB replicated (3×), 65 TB provisioned with headroom.

**Q: When would you shard a PostgreSQL database?**
A: I trigger the sharding conversation at three points: table size exceeds 500M rows or 500 GB, write throughput exceeds 10K writes/second, or replication lag exceeds 5 seconds during peak. Before sharding I exhaust vertical scaling, connection pooling (PgBouncer), read replicas, and table partitioning. Sharding is a last resort because it eliminates cross-shard transactions and complicates the data model.

**Q: How do you handle traffic spikes at a payment gateway?**
A: Three layers. First, horizontal scaling with an auto-scaling group that can spin up 2× capacity in <60 seconds. Second, a circuit breaker on upstream dependencies (bank APIs, fraud service) with graceful degradation. Third, a request queue (SQS or Kafka) in front of the transaction processor so we can absorb spikes without dropping requests. For extreme spikes (Diwali 10×) we pre-scale 24 hours before based on historical patterns and test with load generators to verify capacity.

## Debugging Capacity Estimates

Capacity estimate errors compound — a wrong peak multiplier or missing replication factor can produce an answer that's 10× off.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Storage estimate is 3–4× too low | Replication factor (3×) and growth headroom (2×) not applied | Always multiply raw storage by: replication factor × index overhead × growth headroom |
| Write throughput estimate doesn't match measured production | Estimate used average traffic instead of peak traffic | Apply the peak multiplier (2–3× for typical services, 5× for payment gateways during events) |
| Node count is insufficient under single-node failure | Only N nodes provisioned for N-node workload (no redundancy) | Provision N+1 nodes minimum; for AZ-level failure use 2N (active-active) or 3-AZ spread |
| Database sharding triggered too late (table lock blooms) | Sharding decision deferred past 500M rows or 10K writes/second threshold | Trigger the sharding discussion when you hit 60% of the threshold, not when you've exceeded it |
| Compression ratio assumption produces wrong storage estimate | Assumed 5:1 compression for binary data or unstructured text | Use 3:1 for general JSON logs, 5:1 for structured logs, 1.1:1–2:1 for already-compressed binary data |
| Capacity plan is invalidated by seasonal spike | Plan sized for average traffic without a peak multiplier | Identify the peak multiplier for the specific use case (Diwali 5×, Monday morning CI 3×) and size to that |
| Back-of-envelope calculation loses interviewer confidence | Numbers not grounded in known reference points | Memorize key reference numbers: 86,400s/day, 1KB × 1M requests = 1GB, typical DAU for well-known services |

### Diagnose each

```bash
# Check actual write throughput on a Kubernetes service
kubectl top pods -n production --containers | sort -k4 -rn | head -10

# Review current disk usage and growth rate on a database pod
kubectl exec -n production <db-pod> -- df -h /data

# Measure current replication lag (PostgreSQL)
kubectl exec -n production <replica-pod> -- \
  psql -U postgres -c "SELECT now() - pg_last_xact_replay_timestamp() AS lag;"

# Count rows in a table to track sharding threshold proximity
kubectl exec -n production <db-pod> -- \
  psql -U postgres -c "SELECT reltuples::bigint FROM pg_class WHERE relname = 'events';"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the four-step back-of-envelope capacity method: establish base metrics, compute storage per unit, scale with safety margins — what multipliers are applied at step 3?
2. From memory: how many seconds in a day? How much storage does 1KB × 1 billion requests require?
3. Work through the Uber location service example: 5M drivers pinging every 4 seconds, retain 24 hours — state the write rate, record size, and compressed replicated storage required.
4. Explain N+1 redundancy vs. 2N redundancy — when is each appropriate?
5. State the three database sharding trigger thresholds (row count, write throughput, replication lag) and explain what happens if sharding is introduced too early.
6. Explain the peak multiplier concept — give the right multiplier for a B2C app, a ride-sharing service at peak, and a payment gateway on a festival day.
7. Describe the compression ratios you'd apply for structured logs vs. general JSON vs. binary data.
8. Walk through the payment event store example: 10M transactions/day × 5 state events × 7 years — what is the final provisioned storage figure?

➡ Next: Module 6 — System Design for SRE
