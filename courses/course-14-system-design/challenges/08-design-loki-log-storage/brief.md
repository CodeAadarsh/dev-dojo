# Design a Log Store (Grafana Loki-style)

Your team runs the LGTM observability stack (Loki + Grafana + Tempo + Mimir) for SAP's AI Core platform. The pipeline ingests 100 GB+/day of structured logs from 2 000+ microservices running on Kubernetes. A new service with high-cardinality labels was deployed last week. Grafana dashboard load times went from 2s to 45s. The Loki distributor is dropping chunks. The on-call engineer opens your design review document and asks: *"Why did we build our label index this way, and what do we do about cardinality?"*

You are that design. The LGTM pipeline you built is under fire. Defend the architecture — and explain what went wrong and how to fix it.

## Context

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/08-design-loki-log-storage/
└── design.md    # fill every required section
```

## Why Loki is different from Elasticsearch

The key design decision in Loki is captured in its tagline: *"Like Prometheus, but for logs."* This means:

- **Labels are for index; content is not indexed.** Unlike Elasticsearch (which inverts every token in every log line into an index), Loki stores log chunks compressed on object storage and **only indexes the labels attached to a log stream** (e.g., `{app="payments", env="prod", pod="payments-7d9b4f-xjk2p"}`).
- **Query = label filter + content regex.** `{app="payments"} |= "ERROR"` first narrows to chunks matching the label selector, then scans those chunks line-by-line for the pattern. No inverted index on content.
- **Tradeoff:** index size is tiny (labels only), write amplification is low, but queries that require regex over large chunk sets are expensive.

This is the design decision the interviewer will probe: **when does label-only indexing fail and what do you do?**

## Functional Requirements

1. **Log ingestion** — accept log lines from Promtail/Alloy agents (push model) and OpenTelemetry collectors; support structured JSON logs.
2. **Label-based stream identification** — each log stream is uniquely identified by its label set.
3. **Chunk storage** — compress and store chunks on object store (S3/GCS); flush on size threshold or time.
4. **LogQL query** — filter by label selector + content filter; aggregations (rate, count_over_time, sum).
5. **Tail** — live tail of a label selector (for `grafana-loki --tail` / `logcli`).
6. **Retention** — configurable per-tenant retention; cold tier after 30 days, delete after 90 days (default).
7. **Multi-tenancy** — separate label namespaces and storage per tenant via `X-Scope-OrgID` header.

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Ingest throughput | 100 GB/day uncompressed (peak 2× = 200 GB/day) |
| Compression ratio | ≥ 10:1 (gzip/snappy on structured JSON logs) |
| Query P99 latency | ≤ 10 s for last-24h queries over a single service |
| Index cardinality | ≤ 50 unique label value combinations per label key |
| Chunk flush latency | ≤ 10 min (freshness window) |
| Availability | 99.9% (component failures tolerated via replication) |

## Capacity Estimation

Starting numbers:

| Parameter | Value |
|-----------|-------|
| Raw log volume/day | 100 GB uncompressed |
| Compression ratio | 10:1 |
| Compressed storage/day | 10 GB |
| Number of distinct label streams | 10 000 |
| Avg chunk size (compressed) | 1 MB |
| Chunk flush interval | every 5 minutes |
| Retention | 90 days |

Derive: ingest throughput (MB/s), chunks written per second, total compressed storage for retention window, index size (approximate), and write IOPS to object store.

## Mission

Write `design.md` with all five required sections.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional above; query model (LogQL vs full-text); tenancy |
| `## Capacity` | Derived numbers with arithmetic; compressed vs raw; chunk count; index size |
| `## Architecture` | Ingest path (Distributor → Ingester → Object Store), query path (Query Frontend → Querier → Index + Chunks), ruler for alerting |
| `## Label Index` | What is indexed; cardinality problem definition; why high-cardinality labels (e.g. `pod_id`, `trace_id`) explode the index; mitigation strategies |
| `## Query Path` | Fan-out from query frontend to queriers; chunk fetching from object store; how LogQL pipelines execute; tail via WebSocket |
| `## Retention` | Per-tenant retention config; compaction; tiering to cold storage; delete via table manager or compactor |

### Key design decision the verifier checks

Your `## Label Index` section must mention **cardinality** and either **chunk** or **object store**.

Your `## Architecture` section must describe the **ingest path** (the component chain from agent to storage).

## The cardinality problem — the core design failure

Adding a label `trace_id=<64-char-hex>` to every log line does not give you a good trace search experience. It creates 10M+ unique label values in the index for a single trace_id key. Here is what happens:

```
Normal label (app="payments"):      10 unique values across all services
                                    → index entry: small, fast to scan

High-cardinality label (pod="..."):  2 000 unique pod names
                                    → 2 000 index entries × 90 days = manageable

Ultra-high-cardinality (trace_id):  10M unique trace_id values/day
                                    → 10M × 90 = 900M index entries
                                    → index scan for a time-range query fans out to ALL chunks
                                    → query time: 2s → 45s → timeout
```

The interviewer will ask you: *"A developer added `trace_id` as a Loki label. What breaks and how do you fix it?"*

The answer: **trace_id belongs in Tempo (trace store), not in Loki labels.** In logs, include `trace_id` as a **structured log field** (JSON key in the log line), not as a label. Use `{app="payments"} | json | trace_id="abc123"` — this filters by label first (fast), then parses JSON and filters by field (slower but bounded to the matching chunk set).

## Architecture sketch

```
  Agents (Promtail/Alloy)
       |
       | HTTP push (Loki's push API)
       v
  ┌─────────────────┐
  │   Distributor   │   -- routes by consistent hash on label set
  └────────┬────────┘
           │  gRPC replication (factor 3)
     ┌─────┴──────┐
     v            v
  ┌──────┐    ┌──────┐
  │Ingest│    │Ingest│   -- hold chunks in memory; flush to object store
  │  -er │    │  -er │
  └──┬───┘    └──┬───┘
     │            │
     └─────┬──────┘
           │  chunk upload (gzip/snappy)
           v
     Object Store (S3)
     chunks/tenant/stream_hash/chunk_id.gz

     Index (Cassandra / BoltDB-Shipper / TSDB)
     stream_hash → [chunk_ref, min_ts, max_ts]
           |
           |  query path
           v
  ┌──────────────────┐
  │  Query Frontend  │   -- splits time range, queues sub-queries
  └────────┬─────────┘
           │
      ┌────┴────┐
      v         v
  ┌────────┐ ┌────────┐
  │Querier │ │Querier │  -- fetches index + chunks, executes LogQL
  └────────┘ └────────┘
```

## Why this is a career-defining design question

For Grafana Labs engineering roles specifically, Loki architecture IS the job. The design you document here is 1:1 with their open-source codebase. For any observability engineering role, label cardinality management is a daily operational concern. The specific failure (high-cardinality label degrading query performance) has been reported by dozens of real Loki operators.

## Verify

```bash
bash courses/course-14-system-design/challenges/08-design-loki-log-storage/verify.sh
```

All five sections + cardinality + chunk/object store mentioned → flag printed.
