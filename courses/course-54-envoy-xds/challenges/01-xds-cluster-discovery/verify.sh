#!/usr/bin/env bash
# verify.sh for 01-xds-cluster-discovery
# Checks that Envoy's /clusters admin endpoint shows eds_cluster with a healthy EDS endpoint.
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{eds_dynamic_cluster_discovery}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# ── Find Envoy pod ────────────────────────────────────────────────────────────
ENVOY_POD=$(kubectl get pod -n "$NS" -l app=envoy -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ENVOY_POD" ] || fail "No Envoy pod found in namespace $NS — run setup.sh first"

echo "[1/3] Checking Envoy admin is reachable..."
kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/ready >/dev/null 2>&1 || \
  fail "Envoy admin not reachable — pod may still be starting"
echo "    Admin reachable"

echo "[2/3] Checking eds_cluster appears in /clusters output..."
CLUSTERS=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/clusters 2>/dev/null)
echo "$CLUSTERS" | grep -q "eds_cluster::" || \
  fail "eds_cluster not found in /clusters — confirm the cluster type was changed to EDS and Envoy was restarted"
echo "    eds_cluster found"

echo "[3/3] Checking eds_cluster has at least one HEALTHY endpoint..."
# /clusters output format: eds_cluster::x.x.x.x:8080::health_flags::healthy
echo "$CLUSTERS" | grep "eds_cluster::" | grep -q "healthy" || \
  fail "eds_cluster has no healthy endpoints — xDS server may not have pushed EDS assignments yet"
echo "    eds_cluster has healthy endpoints"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
