#!/usr/bin/env bash
# verify.sh for 03-rate-limit-service
# Sends 11 requests to Envoy and checks the 11th returns 429.
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{rate_limit_429_at_eleven_requests}'

fail() { echo "FAIL: $1" >&2; exit 1; }

ENVOY_POD=$(kubectl get pod -n "$NS" -l app=envoy-rl -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ENVOY_POD" ] || fail "No envoy-rl pod found in namespace $NS — run setup.sh first"

echo "[1/3] Checking Envoy admin is reachable..."
kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/ready >/dev/null 2>&1 || \
  fail "Envoy admin not reachable"
echo "    Admin reachable"

echo "[2/3] Checking ratelimit filter is configured in Envoy..."
CONFIG=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/config_dump 2>/dev/null)
echo "$CONFIG" | grep -q "ratelimit" || \
  fail "ratelimit filter not found in config_dump — uncomment the ratelimit filter config and restart Envoy"
echo "    ratelimit filter found in config"

echo "[3/3] Sending 11 requests and checking the 11th returns 429..."
GOT_429="false"
for i in $(seq 1 11); do
  STATUS=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -S -qO- localhost:10000/ 2>&1 | grep -i "HTTP/" | awk '{print $2}' || echo "000")
  if [ "$STATUS" = "429" ]; then
    GOT_429="true"
    echo "    Request $i returned 429 (rate limit hit)"
    break
  fi
done

[ "$GOT_429" = "true" ] || \
  fail "No 429 received after 11 requests — check that ratelimit filter domain matches ratelimit-config domain ('dojo_domain'), and that ratelimit_cluster points to ratelimit service on port 8081"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
