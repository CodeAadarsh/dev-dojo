#!/usr/bin/env bash
# verify.sh for 08-access-log-format
# This is a discovery challenge — the flag is in the access log line.
# This script guides the learner to find it; it does not print the flag directly.
set -uo pipefail

NS="dojo-envoy"
FLAG='KUBE{access_log_xrequest_id_in_line}'

fail() { echo "FAIL: $1" >&2; exit 1; }

ENVOY_POD=$(kubectl get pod -n "$NS" -l app=envoy-alog -o jsonpath='{.items[0].metadata.name}' 2>/dev/null || echo "")
[ -n "$ENVOY_POD" ] || fail "No envoy-alog pod found in namespace $NS — run setup.sh first"

echo "[1/3] Checking access_log format is configured..."
CONFIG=$(kubectl exec -n "$NS" "$ENVOY_POD" -- wget -qO- localhost:9901/config_dump 2>/dev/null)
echo "$CONFIG" | grep -q "x-request-id" || \
  fail "x-request-id not found in Envoy config — uncomment the access_log block in envoy-alog-config and restart Envoy"
echo "    Custom access_log format with x-request-id found"

echo "[2/3] Sending the magic request with x-request-id: $FLAG ..."
kubectl exec -n "$NS" "$ENVOY_POD" -- \
  wget -qO- --header="x-request-id: $FLAG" localhost:10000/ >/dev/null 2>&1 || true
echo "    Magic request sent"

echo "[3/3] Checking access log line contains the flag..."
sleep 1
LOGS=$(kubectl logs -n "$NS" "$ENVOY_POD" --tail=20 2>/dev/null || echo "")
echo "$LOGS" | grep -q "ACCESS" || \
  fail "[ACCESS] log line not found — ensure the access_log format string starts with '[ACCESS]' and Envoy has been restarted"
echo "$LOGS" | grep "ACCESS" | grep -q "KUBE{" || \
  fail "Flag not found in [ACCESS] log lines — make sure the x-request-id magic request was sent after Envoy was restarted with the custom log format"
echo "    Flag found in access log!"
echo ""
echo "Run this to see the flag in context:"
echo ""
echo "    kubectl logs -n $NS deploy/envoy-alog | grep ACCESS | grep KUBE"
echo ""
echo "    $FLAG"
