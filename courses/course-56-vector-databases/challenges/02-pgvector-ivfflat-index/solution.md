# Solution — pgvector IVFFlat Index

## Steps

1. Connect to the pod:

```bash
kubectl -n dojo-pgvector exec -it sts/postgres-pgvector -- psql -U pguser -d vectordb
```

2. Confirm the extension and table exist:

```sql
\dx          -- should show pgvector
\d documents -- shows columns: id, content, embedding vector(384)
SELECT COUNT(*) FROM documents;  -- should return 5000
```

3. Create the IVFFlat index:

```sql
CREATE INDEX idx_docs_embedding ON documents
  USING ivfflat (embedding vector_cosine_ops)
  WITH (lists = 70);
```

4. Verify the index is used:

```sql
SET ivfflat.probes = 10;
EXPLAIN (ANALYZE, FORMAT TEXT)
SELECT id, content
FROM documents
ORDER BY embedding <=> (SELECT embedding FROM documents LIMIT 1)
LIMIT 5;
```

You should see `Index Scan using idx_docs_embedding`.

## Why lists=70

Rule of thumb: `lists ≈ sqrt(N)` for N <= 1M rows. For N=5000: sqrt(5000) ≈ 71. The verifier accepts any value >= 10; 70 or 100 are both correct.

## Why vector_cosine_ops

The embeddings in this table are raw random floats (not L2-normalised). Using cosine distance (`<=>`) is appropriate for text embeddings where you care about direction, not magnitude. The operator class must match the distance operator you use at query time — mixing `vector_l2_ops` index with `<=>` queries defeats the index.
