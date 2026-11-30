# Solution — Weaviate Multi-Tenancy

## Steps

```bash
# 1. Port-forward
kubectl -n dojo-weaviate port-forward svc/weaviate 8080:80 &
sleep 3

# 2. Create Article class with multi-tenancy enabled
curl -s -X POST http://localhost:8080/v1/schema \
  -H "Content-Type: application/json" \
  -d '{
    "class": "Article",
    "multiTenancyConfig": {"enabled": true},
    "vectorizer": "none",
    "properties": [
      {"name": "title",   "dataType": ["text"]},
      {"name": "content", "dataType": ["text"]}
    ]
  }'

# 3. Add 3 tenants in a single request
curl -s -X POST http://localhost:8080/v1/schema/Article/tenants \
  -H "Content-Type: application/json" \
  -d '[
    {"name": "tenant-alpha"},
    {"name": "tenant-beta"},
    {"name": "tenant-gamma"}
  ]'

# 4. Verify
curl -s http://localhost:8080/v1/schema/Article/tenants
```

## Why Multi-Tenancy Matters

Without multi-tenancy, all customers in a SaaS product share the same HNSW index. A query from customer A can retrieve documents from customer B if their embeddings are similar. With multi-tenancy:

- Each tenant has an isolated HNSW index shard.
- Queries are automatically scoped to the tenant's shard.
- Tenants can be independently hot (RAM) or cold (disk) — a customer who hasn't logged in for a month has their shard paged out.

## Tenant Lifecycle

```bash
# Mark a tenant COLD to free RAM
curl -X PUT http://localhost:8080/v1/schema/Article/tenants \
  -H "Content-Type: application/json" \
  -d '[{"name": "tenant-beta", "activityStatus": "COLD"}]'

# Delete a tenant and all its data
curl -X DELETE http://localhost:8080/v1/schema/Article/tenants \
  -H "Content-Type: application/json" \
  -d '["tenant-gamma"]'
```
