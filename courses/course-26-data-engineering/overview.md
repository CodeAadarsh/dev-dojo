# Data Engineering — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Python + SQL, pip install pytest pandas pyarrow, Docker optional for Kafka demos  
> **Topics:** data-engineering, etl, kafka, airflow, spark, streaming, lakehouse

---

## About This Course

Build the pipelines that feed everything: ETL vs ELT, batch vs stream, ingestion & change-data-capture, streaming (Kafka topics/partitions/consumer-groups, windowed aggregation), batch processing & Spark concepts, orchestration (DAGs, scheduling, backfills, idempotency), storage & modeling (data lake/warehouse/lakehouse, Parquet partitioning, star schema), and data quality / contracts / lineage — each a runnable, pytest-judged exercise.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Data Engineering Foundations

> **Module 01 · Course 26** — Before you land in streaming pipelines or cluster tuning, you need the foundational vocabulary tight. This module covers the conceptual layer that every architecture decision in data engineering traces back to: the OLTP/OLAP split, ETL vs ELT, batch vs streaming, the modern data stack, and the two properties that determine whether your pipeline is correct — idempotency and the medallion tiering contract.

### Module 02: Ingestion & Change Data Capture

> **Module 02 · Course 26** — Getting data into your pipeline is deceptively complex. The easy part is the first full load; the hard part is every subsequent load: detecting what changed, handling out-of-order updates, merging partial updates into existing rows, and not duplicating anything when your extractor retries. This module covers the full ingestion spectrum — from a simple incremental query to log-based CDC — plus the correctness guarantees each approach provides.

### Module 03: Streaming with Kafka

> **Module 03 · Course 26** — Kafka is the nervous system of most large-scale data platforms. You've probably already published to a topic or consumed from one. This module goes past the basics: how partitions determine ordering and parallelism, what consumer group rebalancing costs and when to tune it, the actual mechanics of each delivery semantic (and why "exactly-once" is more nuanced than it sounds), and the hard parts of windowed stateful processing that bite you when event time diverges from processing time.

### Module 04: Batch Processing & Spark

> **Module 04 · Course 26** — Spark is the dominant batch processing engine for large-scale data. You have almost certainly used it through a managed service (Databricks, AWS Glue, Dataproc). This module covers what actually happens under the hood: how the dataframe model maps to distributed execution, what shuffles cost and why avoiding them matters, how skewed data kills a job that looks fine on average, and how lazy evaluation lets you reason about query plans before they run. These are the concepts that separate someone who submits Spark jobs from someone who tunes them.

### Module 05: Orchestration (Airflow & DAGs)

> **Module 05 · Course 26** — Airflow is the lingua franca of data orchestration. If you have touched a data platform at scale you have debugged a DAG. This module covers how scheduling, backfills, and the executor model actually work — not the UI tour, but the mental model that keeps you out of the 3 a.m. incident at the quarter close.

### Module 06: Storage & Modeling

> **Module 06 · Course 26** — The pipeline delivered the data. Now where does it live, and in what shape? The difference between a data warehouse that serves 200ms BI queries and one that grinds through 20-minute full-table scans is almost entirely storage layout and schema design — not hardware. This module covers the decisions that compound over years of data growth.

### Module 07: Data Quality & Governance

> **Module 07 · Course 26** — Your pipeline runs green, your DAG shows all-success. Your stakeholders just filed a P1 because the weekly revenue number is 12% off. Data quality failures are silent by default — they produce no stacktrace, no alert, no red dashboard. Governance is the system you build so that silence stops being acceptable.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | ETL Transform: Parse, Clean, Derive | Medium | verifier | 35 min | 20 pts |
| 2 | Incremental Upsert: Idempotent CDC Merge | Hard | verifier | 45 min | 25 pts |
| 3 | Windowed Stream: Tumbling Windows with Late Events | Hard | verifier | 50 min | 25 pts |
| 4 | Mini DAG Orchestrator | Hard | verifier | 45 min | 25 pts |
| 5 | Parquet Star Schema | Medium | verifier | 35 min | 20 pts |
| 6 | Data Quality Gate | Hard | verifier | 45 min | 25 pts |

### Challenge Objectives

**1. ETL Transform: Parse, Clean, Derive:** Implement a pandas ETL transform that cleans a messy CSV — normalising types, deriving columns, and dropping bad rows — until the output frame matches a target schema exactly.
**2. Incremental Upsert: Idempotent CDC Merge:** Implement an idempotent merge that applies a CDC feed (inserts, updates, deletes) to a base table and produces a consistent final state regardless of how many times the feed is re-applied.
**3. Windowed Stream: Tumbling Windows with Late Events:** Implement a tumbling-window aggregation over a deterministic in-process event stream, handling out-of-order events within an allowed lateness and emitting correct per-window sums per key.
**4. Mini DAG Orchestrator:** Implement a mini DAG orchestrator: topological execution, cycle detection, and per-task retry with downstream failure propagation — no Airflow required.
**5. Parquet Star Schema:** Model a denormalized dataset into a star schema (one fact table + two dimension tables) and write the fact table to partitioned Parquet, verifiable by a pytest harness.
**6. Data Quality Gate:** Implement a data-contract validator that checks schema, non-null, uniqueness, value range, and freshness — returning a structured report and raising on violation.

---

## Suggested Learning Order

```
Module 1: Data Engineering Foundations
  ↓
Module 2: Ingestion & Change Data Capture
  ↓
Module 3: Streaming with Kafka
  ↓
Module 4: Batch Processing & Spark
  ↓
Module 5: Orchestration (Airflow & DAGs)
  ↓
Module 6: Storage & Modeling
  ↓
Module 7: Data Quality & Governance
  ↓
Challenge 1: ETL Transform: Parse, Clean, Derive
  ↓
Challenge 2: Incremental Upsert: Idempotent CDC Merge
  ↓
Challenge 3: Windowed Stream: Tumbling Windows with Late Events
  ↓
Challenge 4: Mini DAG Orchestrator
  ↓
Challenge 5: Parquet Star Schema
  ↓
Challenge 6: Data Quality Gate
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
