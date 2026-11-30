#!/usr/bin/env bash
# verify.sh — Challenge 05: Connection details Secret
set -uo pipefail

NS=dojo-crossplane
FLAG='KUBE{connection_detail_secret_exported}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check namespace
kubectl get namespace "$NS" >/dev/null 2>&1 \
  || fail "namespace '$NS' not found — run setup.sh first"

# Check DojoDB claim exists
kubectl -n "$NS" get dojodbs.platform.dojo.io my-db >/dev/null 2>&1 \
  || fail "DojoDB claim 'my-db' not found in '$NS' — apply the claim first"

# Check claim is Synced
CLAIM_SYNCED=$(kubectl -n "$NS" get dojodbs.platform.dojo.io my-db \
  -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null)
[ "$CLAIM_SYNCED" = "True" ] \
  || fail "DojoDB claim 'my-db' is not Synced (${CLAIM_SYNCED:-Unknown}) — check Composition is correct and claim has writeConnectionSecretToRef"

# Check the connection Secret exists
kubectl -n "$NS" get secret my-db-conn >/dev/null 2>&1 \
  || fail "Secret 'my-db-conn' not found in '$NS' — ensure the claim has spec.writeConnectionSecretToRef.name=my-db-conn"

# Check Secret has 'endpoint' key
ENDPOINT_B64=$(kubectl -n "$NS" get secret my-db-conn \
  -o jsonpath='{.data.endpoint}' 2>/dev/null)
[ -n "$ENDPOINT_B64" ] \
  || fail "Secret 'my-db-conn' has no 'endpoint' key — the Composition must declare a connectionDetail with name=endpoint"

# Decode and check value
ENDPOINT=$(printf '%s' "$ENDPOINT_B64" | base64 -d 2>/dev/null)
[ "$ENDPOINT" = "postgres.dojo-crossplane.svc.cluster.local:5432" ] \
  || fail "Secret endpoint value must be 'postgres.dojo-crossplane.svc.cluster.local:5432' (found: '${ENDPOINT:-empty}')"

echo "OK DojoDB claim 'my-db': Synced=True"
echo "OK Secret 'my-db-conn' in $NS: endpoint=postgres.dojo-crossplane.svc.cluster.local:5432"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
