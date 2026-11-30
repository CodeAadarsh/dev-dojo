# Log Volume Diet

Your team runs a 100 GB/day log pipeline on Loki. At $0.50/GB ingest cost (Grafana Cloud pricing), that's $50/day — $1,500/month — just to ingest logs, before storage and query costs.

The SRE audit shows that 60% of ingested data is DEBUG logs from the application layer: SQL queries, cache hits, serialization traces. Useful during local development. Useless in production. Never queried.

Your task: write a filter that cuts log volume by at least 60% while guaranteeing zero loss of ERROR and FATAL lines.

## Work directory

```
~/.kube-dojo-work/course-47/07-log-volume-diet/
├── logs.txt          ← 1000 log lines (600 DEBUG, 200 INFO, 100 WARN, 80 ERROR, 20 FATAL)
├── filter.py         ← YOUR filter to implement
└── checker.py        ← validates filtered_logs.txt
```

## Log format

```
[1730000000] DEBUG api-gateway — SQL: SELECT id, name FROM products WHERE category_id=42
[1730000003] INFO  order-service — Request processed: POST /api/v1/orders 200 OK in 142ms
[1730000006] WARN  payment-service — Retry attempt 2/3 for payment gateway request
[1730000009] ERROR order-service — Connection pool exhausted: max_pool_size=50 exceeded
[1730000012] FATAL api-gateway — FATAL: OOMKilled — heap dump written to /tmp/heapdump.hprof
```

## Filtering strategy

| Level | Volume | Action | Rationale |
|-------|--------|--------|-----------|
| DEBUG | 60% | Drop all | Never needed in production. Alert on ERROR, debug with traces |
| INFO  | 20% | Sample 10% | High-volume routine events; keep a statistical sample |
| WARN  | 10% | Keep all | Action signals that may need investigation |
| ERROR |  8% | Keep all | Must never be lost — these are incidents |
| FATAL |  2% | Keep all | Must never be lost — these are outages |

After filtering:
```
Dropped: 600 DEBUG + 180 INFO (90% sample) = 780 lines (78% reduction)
Kept:    20 INFO + 100 WARN + 80 ERROR + 20 FATAL = 220 lines
```

78% > 60% threshold ✓, all ERROR/FATAL preserved ✓

## Sampling requirement

INFO sampling must be **deterministic** — produce the same output on each run. Use a counter (`keep every Nth INFO line`) rather than `random`. This is important for log pipeline reproducibility and audit trails.

## Mission

Complete `filter.py`:

1. `get_level(line)` — extract the level string (DEBUG/INFO/WARN/ERROR/FATAL) from a line
2. `should_keep(line, info_counter)` — return True to keep, False to drop
3. Write kept lines to `filtered_logs.txt`

## Verify checks

`verify.sh` checks:
1. `filter.py` runs without error
2. `filtered_logs.txt` has ≥60% volume reduction (at most 400 lines)
3. ALL ERROR lines from input appear in output
4. ALL FATAL lines from input appear in output

```bash
bash courses/course-47-finops-cloud-cost/challenges/07-log-volume-diet/verify.sh
```

## Production context: 100 GB/day pipeline

At SAP scale, a 100 GB/day Loki pipeline has these cost components:
```
Ingest:  100 GB/day × $0.50/GB = $50/day
Storage: 100 GB/day × 30 days × $0.01/GB-month = $30/month
Queries: variable, based on query rate and label selectivity

Monthly total (before filtering): ~$1,580/month
After 78% volume reduction:
  Ingest:  22 GB/day × $0.50 × 30 = $330/month
  Storage: 22 GB × 30 × $0.01 = $6.60/month
  Total:   ~$337/month

Savings: $1,580 - $337 = $1,243/month (79% cost reduction)
```

The same filter logic, implemented as a Grafana Alloy pipeline stage:
```river
loki.process "filter_debug" {
  forward_to = [loki.write.default.receiver]

  stage.match {
    selector    = "{level=\"DEBUG\"}"
    action      = "drop"
    drop_counter_reason = "debug_filtered"
  }

  stage.sampling {
    rate     = 0.10
    selector = "{level=\"INFO\"}"
  }
}
```
