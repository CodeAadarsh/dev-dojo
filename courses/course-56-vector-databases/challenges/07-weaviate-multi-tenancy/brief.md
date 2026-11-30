# Challenge 7 — Weaviate Multi-Tenancy Setup

## Situation

Weaviate 1.25.0 is running in the `dojo-weaviate` namespace. You need to configure it for a multi-tenant SaaS use case where each tenant's data is isolated in its own HNSW index.

## Task

1. Create a Weaviate class called `Article` with multi-tenancy enabled.
2. Add 3 tenants to the `Article` class: `tenant-alpha`, `tenant-beta`, `tenant-gamma`.
3. Verify the tenants are listed.

## Access

Port-forward Weaviate and use its REST API:

```bash
kubectl -n dojo-weaviate port-forward svc/weaviate 8080:80 &
```

Or execute curl directly inside the pod:

```bash
kubectl -n dojo-weaviate exec deploy/weaviate-client -- curl http://weaviate/v1/schema
```

## REST API

**Create class with multi-tenancy**:

```bash
curl -X POST http://localhost:8080/v1/schema \
  -H "Content-Type: application/json" \
  -d '{
    "class": "Article",
    "multiTenancyConfig": {"enabled": true},
    "properties": [
      {"name": "title", "dataType": ["text"]},
      {"name": "content", "dataType": ["text"]}
    ]
  }'
```

**Add tenants**:

```bash
curl -X POST http://localhost:8080/v1/schema/Article/tenants \
  -H "Content-Type: application/json" \
  -d '[
    {"name": "tenant-alpha"},
    {"name": "tenant-beta"},
    {"name": "tenant-gamma"}
  ]'
```

**List tenants** (to verify):

```bash
curl http://localhost:8080/v1/schema/Article/tenants
```

## Verification

```bash
bash challenges/07-weaviate-multi-tenancy/verify.sh
```

The verifier uses `kubectl exec` + `curl` inside the pod to list tenants for the `Article` class and checks that `tenant-alpha`, `tenant-beta`, and `tenant-gamma` are all present.
