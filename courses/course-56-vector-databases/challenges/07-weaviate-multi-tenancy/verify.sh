#!/usr/bin/env bash
set -uo pipefail

FLAG='KUBE{weaviate_multi_tenant_three_classes}'

NS="dojo-weaviate"

fail() { echo "FAIL: $1" >&2; exit 1; }

kubectl get ns "$NS" >/dev/null 2>&1 || fail "namespace '$NS' missing — run setup.sh first"

POD=$(kubectl -n "$NS" get pod -l app=weaviate \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null)
[ -n "$POD" ] || fail "no Weaviate pod found in $NS — run setup.sh first"

READY=$(kubectl -n "$NS" get pod "$POD" \
  -o jsonpath='{.status.conditions[?(@.type=="Ready")].status}')
[ "$READY" = "True" ] || fail "Weaviate pod $POD is not Ready"

# Check the Article class exists
CLASS_STATUS=$(kubectl -n "$NS" exec "$POD" -- \
  curl -sf http://localhost:8080/v1/schema/Article 2>/dev/null | grep -c '"class":"Article"' || echo "0")
[ "$CLASS_STATUS" -gt 0 ] || \
  fail "class 'Article' not found — create it with multiTenancyConfig.enabled=true"

# Check multiTenancyConfig.enabled
MT_ENABLED=$(kubectl -n "$NS" exec "$POD" -- \
  curl -sf http://localhost:8080/v1/schema/Article 2>/dev/null | grep -c '"enabled":true' || echo "0")
[ "$MT_ENABLED" -gt 0 ] || \
  fail "class 'Article' exists but multiTenancyConfig.enabled is not true — delete and recreate with enabled:true"

# Fetch tenant list
TENANTS=$(kubectl -n "$NS" exec "$POD" -- \
  curl -sf http://localhost:8080/v1/schema/Article/tenants 2>/dev/null)

[ -n "$TENANTS" ] || fail "tenant list is empty — add tenants: tenant-alpha, tenant-beta, tenant-gamma"

echo "$TENANTS" | grep -q "tenant-alpha" || \
  fail "tenant 'tenant-alpha' not found — add it via POST /v1/schema/Article/tenants"
echo "$TENANTS" | grep -q "tenant-beta" || \
  fail "tenant 'tenant-beta' not found — add it via POST /v1/schema/Article/tenants"
echo "$TENANTS" | grep -q "tenant-gamma" || \
  fail "tenant 'tenant-gamma' not found — add it via POST /v1/schema/Article/tenants"

echo "Weaviate pod         : $POD"
echo "Class                : Article"
echo "Multi-tenancy        : enabled"
echo "Tenants              : tenant-alpha, tenant-beta, tenant-gamma — all present"
echo ""
echo "Multi-tenancy verified."
echo "Submit this flag in the platform:"
echo ""
echo "    $FLAG"
