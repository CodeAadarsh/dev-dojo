# Challenge 2 — pgvector IVFFlat Index

## Situation

Postgres with pgvector is deployed in the `dojo-pgvector` namespace. The `vectordb` database contains a `documents` table with 5,000 rows, each with a `embedding vector(384)` column loaded from a sample corpus. There is currently no index on this column — every similarity query performs a sequential scan across all 5,000 vectors.

Your task: create an IVFFlat index on the `embedding` column using the cosine distance operator, with a `lists` value appropriate for the row count.

## Access

```bash
kubectl -n dojo-pgvector exec -it sts/postgres-pgvector -- \
  psql -U pguser -d vectordb
```

Or via port-forward:
```bash
kubectl -n dojo-pgvector port-forward svc/postgres-pgvector 5432:5432 &
psql postgresql://pguser:pgpass@localhost:5432/vectordb
```

## Task

Inside `vectordb`, create an IVFFlat index on the `embedding` column with cosine distance:

```sql
CREATE INDEX <name> ON documents
  USING ivfflat (embedding vector_cosine_ops)
  WITH (lists = <N>);
```

Requirements:
- Index type: `ivfflat`
- Operator class: `vector_cosine_ops`
- `lists` value: between 50 and 150 (appropriate for 5,000 rows; rule of thumb is sqrt(N))

## Verification

```bash
bash <path>/verify.sh
```

The verifier uses `kubectl exec` to query `pg_indexes` and confirms an IVFFlat index exists on the `embedding` column with `vector_cosine_ops`.

## Hints

- For N=5000 rows: `sqrt(5000) ≈ 71` — so `lists=70` or `lists=100` are both fine.
- The index name does not matter — any name passes verification.
- You can confirm the index was created with: `\d documents` in psql.
- If you see `ERROR: type "vector" does not exist`, the extension is not enabled yet: `CREATE EXTENSION IF NOT EXISTS vector;`
