# Module 3 — pgvector Deep Dive

## pgvector Overview

pgvector is a PostgreSQL extension that adds a `vector` data type and two ANN index types: `ivfflat` and `hnsw`. It is the pragmatic choice when you already operate Postgres and your vector dataset is under ~10M rows.

```sql
CREATE EXTENSION IF NOT EXISTS vector;
```

## The vector Data Type

```sql
-- define a column
ALTER TABLE documents ADD COLUMN embedding vector(1536);

-- insert
INSERT INTO documents (content, embedding)
VALUES ('hello world', '[0.1, 0.2, ..., 0.9]');

-- or use pgvector helper (psycopg3)
cursor.execute(
    "INSERT INTO documents (content, embedding) VALUES (%s, %s)",
    ("hello world", embedding_list)
)
```

Maximum dimension: 16000 (pgvector ≥ 0.7). For exact KNN with no index, there is no dimension limit.

## Distance Operators

| Operator | Metric | Use when |
|----------|--------|----------|
| `<->` | L2 (Euclidean) | non-normalised vectors |
| `<=>` | Cosine distance (1 - cos_sim) | normalised text embeddings |
| `<#>` | Negative dot product | normalised text embeddings (same as cosine after norm) |
| `<+>` | L1 (Manhattan) | pgvector ≥ 0.7 |

```sql
-- top-5 nearest by cosine
SELECT id, content, 1 - (embedding <=> '[...]') AS similarity
FROM documents
ORDER BY embedding <=> '[...]'
LIMIT 5;
```

## IVFFlat Index

IVFFlat in pgvector is an inverted-file flat index — no product quantisation, so full-precision distance computation within probed cells.

```sql
-- create: list count rule of thumb: sqrt(N) for N <= 1M
CREATE INDEX ON documents USING ivfflat (embedding vector_cosine_ops)
  WITH (lists = 100);

-- set probes for this session (or use SET LOCAL inside a transaction)
SET ivfflat.probes = 10;
```

**lists** (nlist): number of Voronoi cells. Rule of thumb: `sqrt(N)` for N <= 1M, `N/1000` for N > 1M. Too few lists → cells too large → scanning too many vectors per probe. Too many lists → training slower → entry point clustering poor at build time.

**probes**: cells to scan per query. Default 1 (terrible recall). Good starting point: 10. Use `EXPLAIN ANALYZE` to verify index is being used.

```sql
EXPLAIN (ANALYZE, BUFFERS, FORMAT TEXT)
SELECT id FROM documents
ORDER BY embedding <=> query_vec LIMIT 10;
```

If you see `Seq Scan` instead of `Index Scan`, either:
- the planner decided the index is not selective enough (too few rows)
- `enable_seqscan` is on and cost estimate favours full scan
- the index was not built on the same operator (vector_cosine_ops vs vector_l2_ops)

### IVFFlat Build Requirements

The index needs training data to cluster. If you create the index on an empty table then bulk-load, the index is built incrementally with no clustering — recall drops to near-exact-scan levels. Best practice: load all data first, then `CREATE INDEX`.

```sql
-- good
COPY documents (content, embedding) FROM 'data.csv';
CREATE INDEX idx_docs_emb ON documents USING ivfflat (embedding vector_cosine_ops) WITH (lists=200);

-- bad (index built with no training data)
CREATE INDEX ... USING ivfflat ...;
COPY documents ...;    -- triggers slow incremental inserts into unclusterd cells
```

## HNSW Index (pgvector ≥ 0.5)

```sql
CREATE INDEX ON documents USING hnsw (embedding vector_cosine_ops)
  WITH (m = 16, ef_construction = 128);

-- set ef at query time
SET hnsw.ef_search = 100;
```

**m**: max edges per node. Default 16. Range 2–100. Higher = better recall, more memory.  
**ef_construction**: beam width during build. Default 64. Range m+1–1000.

HNSW in pgvector supports incremental inserts (unlike IVFFlat whose clusters degrade). But inserting into an HNSW index with high `ef_construction` is slower than IVFFlat.

### HNSW Memory

```
memory ≈ N × (d × 4 + M × 2 × 8)   bytes
```

For N=1M, d=1536, M=16: ~7 GB. Ensure `shared_buffers` and OS page cache are large enough.

## Index Quality: VACUUM and bloat

After heavy deletes or updates, vector indexes accumulate dead tuples:

```sql
VACUUM ANALYZE documents;

-- check index bloat
SELECT relname, pg_size_pretty(pg_total_relation_size(oid))
FROM pg_class
WHERE relname LIKE 'idx_docs%';
```

For HNSW, deleted nodes stay in the graph until VACUUM removes them. High tombstone ratio degrades recall because neighbours may be dead. Monitor `n_dead_tup` in `pg_stat_user_tables`.

## EXPLAIN ANALYZE Output Interpretation

```
Index Scan using idx_docs_emb on documents  (cost=0.26..281.96 rows=5 width=72)
                                              (actual time=1.823..3.741 rows=5 loops=1)
  Order By: (embedding <=> '[...]'::vector)
Buffers: shared hit=432 read=81
Planning Time: 0.145 ms
Execution Time: 3.892 ms
```

Key numbers:
- **Buffers hit/read**: ratio of cache hits. High `read` means working set exceeds `shared_buffers`.
- **actual rows vs estimated rows**: planner often underestimates for vector queries; this rarely affects index selection.
- **Execution Time**: includes index scan + re-check. For cosine with HNSW at ef=100, expect 2–8 ms on commodity hardware for 1M rows.

If you see `Recheck Cond: ...` with high `Rows Removed by Recheck`, the index is scanning many candidates that fail the final distance check — increase ef_search.

## Parallel Index Build

```sql
-- pgvector ≥ 0.7 supports parallel HNSW build
SET max_parallel_maintenance_workers = 4;
SET maintenance_work_mem = '2GB';
CREATE INDEX ...;
```

## Combining Vector Search with Scalar Filters

The critical performance pattern: pre-filter with a B-tree index, then ANN:

```sql
-- bad: ANN on all 10M rows, then filter
SELECT * FROM docs ORDER BY embedding <=> $1 LIMIT 10
WHERE category = 'engineering';     -- filter AFTER sort — always full scan

-- good: filter first (uses B-tree), ANN on the small result set
SELECT * FROM (
  SELECT * FROM docs WHERE category = 'engineering'
) sub
ORDER BY embedding <=> $1 LIMIT 10;
```

pgvector does not (as of 0.7) support hybrid bitmap + ANN natively. For small cardinality filters (< 10% of table), the subquery pattern works. For large cardinalities, consider Qdrant's native payload filtering (Module 4).

## Connection and Pooling Setup

```python
# psycopg3 + pgvector
import psycopg
from pgvector.psycopg import register_vector

conn = psycopg.connect("postgresql://user:pass@localhost/db")
register_vector(conn)

with conn.cursor() as cur:
    cur.execute(
        "SELECT id FROM documents ORDER BY embedding <=> %s LIMIT 5",
        (embedding_array,)
    )
    rows = cur.fetchall()
```

## pgvector vs Purpose-Built Vector DBs

| Concern | pgvector | Qdrant / Weaviate |
|---------|----------|-------------------|
| ACID + SQL joins | Yes | No (or limited) |
| Payload filtering | Subquery workaround | Native, indexed |
| Index types | ivfflat, hnsw | hnsw + disk index |
| Sparse vectors | No (0.8+: sparsevec) | Yes (Qdrant 1.7+) |
| Multi-tenancy | Schema / row-level security | Native (Qdrant 1.1+, Weaviate 1.20+) |
| Clustering | No (single node) | Yes (Qdrant distributed, Weaviate replication) |
| Ops familiarity | Same as PG | Separate deployment |

Use pgvector when: you already run Postgres, your dataset is < 10M vectors, and your team operates SQL databases. Migrate to Qdrant/Weaviate when: you need sub-5 ms p99, payload filtering on complex schemas, or horizontal sharding.


## Debugging pgvector

pgvector issues often look like ordinary PostgreSQL query planner problems—the vector-specific layer adds index type selection and operator class subtleties on top.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `CREATE INDEX` runs for hours on a large table | IVF lists not pre-computed; `ef_construction` too high for data size | Reduce `ef_construction`; set `max_parallel_maintenance_workers` |
| ANN index not used by query planner | `enable_seqscan = on` forces sequential scan; or table is small | `SET enable_seqscan = off` in session for testing; check `EXPLAIN` output |
| `<=>` returns wrong results after `SET enable_seqscan = off` | Query uses wrong operator class (cosine vs L2) | Confirm index was created with matching operator class |
| Index creation fails: `ERROR: could not create index` | Vector dimensionality mismatch or NULL vectors in column | `ALTER TABLE … ALTER COLUMN … SET NOT NULL`; fix dimension |
| `ivfflat` recall is poor | `lists` count too high relative to data size; default `probes` too low | Rule of thumb: `lists = sqrt(n)`; set `ivfflat.probes = 10` |
| Connection pool exhausted under load | `pgvector` queries are CPU-bound; each holds connection during scan | Use PgBouncer in transaction mode; add read replicas |
| `HNSW` index takes 2× RAM of data | HNSW stores M links per node in RAM | Use `m=8` for memory-constrained environments; consider IVF-flat |
| Query latency spikes with concurrent writes | HNSW locking on insert blocks reads | Batch inserts off-peak; use Qdrant for high-concurrency write workloads |

### Diagnose each

```bash
# Check which index is being used
EXPLAIN (ANALYZE, BUFFERS)
SELECT id FROM documents
ORDER BY embedding <=> '[...]'::vector
LIMIT 10;

# Check index size and type
SELECT
  indexname,
  pg_size_pretty(pg_relation_size(indexname::regclass)) AS index_size,
  indexdef
FROM pg_indexes
WHERE tablename = 'documents';

# Check current probes setting
SHOW ivfflat.probes;
SET ivfflat.probes = 20;

# Count NULL or wrong-dimension vectors
SELECT COUNT(*) FROM documents WHERE embedding IS NULL;
SELECT COUNT(*) FROM documents WHERE vector_dims(embedding) != 1536;
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. What are the two ANN index types pgvector supports, and when would you choose each?
2. `EXPLAIN` shows a sequential scan despite an HNSW index on the embedding column. Name two reasons the planner might ignore the index.
3. What is the rule of thumb for setting `ivfflat.lists` relative to the number of vectors?
4. How does pgvector compare to Qdrant for multi-tenant workloads, and what is the recommended approach for multi-tenancy in pgvector?
5. You switch the similarity metric from L2 to cosine. What must you do to the existing index?
6. What does `probes` control in IVF-flat queries, and what does increasing it trade?
7. Why does pgvector HNSW hold graph connections in RAM, and what is the memory implication at 10M × 1536d vectors?
8. Under what conditions should you migrate from pgvector to a purpose-built vector database like Qdrant?
9. How do you verify that two vectors stored in pgvector have the correct dimensionality?

➡ Next: Module 4 — Qdrant & Weaviate (`04-qdrant-weaviate.md`)