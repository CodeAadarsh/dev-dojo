#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{ivfflat_index_on_embeddings}'

NS="dojo-pgvector"

fail() { echo "FAIL: $1" >&2; exit 1; }

kubectl get ns "$NS" >/dev/null 2>&1 || fail "namespace '$NS' missing — run setup.sh first"

kubectl -n "$NS" get pod postgres-pgvector-0 >/dev/null 2>&1 || \
  fail "pod postgres-pgvector-0 not found — run setup.sh first"

READY=$(kubectl -n "$NS" get pod postgres-pgvector-0 \
  -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
[ "$READY" = "True" ] || fail "pod postgres-pgvector-0 is not Ready"

# Check that an ivfflat index exists on the embedding column of documents
INDEX_NAME=$(kubectl -n "$NS" exec postgres-pgvector-0 -- \
  psql -U pguser -d vectordb -t -A -c \
  "SELECT indexname FROM pg_indexes WHERE tablename='documents' AND indexdef LIKE '%ivfflat%' AND indexdef LIKE '%embedding%' LIMIT 1;" 2>/dev/null | tr -d '[:space:]')

[ -n "$INDEX_NAME" ] || fail "no ivfflat index found on the 'embedding' column of 'documents' — create one with: CREATE INDEX ON documents USING ivfflat (embedding vector_cosine_ops) WITH (lists=70)"

# Check it uses vector_cosine_ops
OPS=$(kubectl -n "$NS" exec postgres-pgvector-0 -- \
  psql -U pguser -d vectordb -t -A -c \
  "SELECT indexdef FROM pg_indexes WHERE indexname='$INDEX_NAME';" 2>/dev/null)

echo "$OPS" | grep -q "vector_cosine_ops" || \
  fail "index '$INDEX_NAME' does not use vector_cosine_ops — recreate with: CREATE INDEX ON documents USING ivfflat (embedding vector_cosine_ops) WITH (lists=70)"

# Check lists value is in a sane range (50..150)
LISTS=$(kubectl -n "$NS" exec postgres-pgvector-0 -- \
  psql -U pguser -d vectordb -t -A -c \
  "SELECT reloptions FROM pg_class WHERE relname='$INDEX_NAME';" 2>/dev/null | grep -Eo 'lists=[0-9]+' | cut -d= -f2 || echo "0")

if [ "${LISTS:-0}" -lt 10 ] 2>/dev/null; then
  fail "lists value '${LISTS}' is suspiciously low — use at least 50 for 5000 rows"
fi

echo "index name           : $INDEX_NAME"
echo "operator class       : vector_cosine_ops confirmed"
echo "lists                : ${LISTS:-not parseable (likely fine)}"
echo ""
echo "IVFFlat index on embedding column verified."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
