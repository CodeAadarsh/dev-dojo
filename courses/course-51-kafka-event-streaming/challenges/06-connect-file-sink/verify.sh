#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-kafka"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: FileStreamSinkConnector"

# Get the kafka-connect pod name
CONNECT_POD=$(kubectl get pod -n "$NAMESPACE" -l app=kafka-connect \
  -o jsonpath='{.items[0].metadata.name}' 2>/dev/null) \
  || fail "No kafka-connect pod found in dojo-kafka. Is the Deployment running?"

[ -n "$CONNECT_POD" ] || fail "No kafka-connect pod found."

echo "Connect pod: $CONNECT_POD"

# Check the connector exists and is RUNNING via REST API from kafka-client
CONNECTOR_STATUS=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  curl -sf http://kafka-connect-svc:8083/connectors/file-sink-test/status 2>/dev/null) \
  || fail "Connector 'file-sink-test' not found. Create it first via the Connect REST API."

echo "Connector status: $CONNECTOR_STATUS"

# Check connector state is RUNNING (no jq — use grep)
echo "$CONNECTOR_STATUS" | grep -q '"RUNNING"' \
  || fail "Connector 'file-sink-test' is not in RUNNING state. Check: kubectl logs $CONNECT_POD -n $NAMESPACE"

# Check the output file exists in the Connect pod
kubectl exec "$CONNECT_POD" -n "$NAMESPACE" -- \
  test -f /tmp/sink-output.txt \
  || fail "File /tmp/sink-output.txt does not exist in the Connect pod. Wait for the connector to run, or check connector status."

# Count lines in the output file
LINE_COUNT=$(kubectl exec "$CONNECT_POD" -n "$NAMESPACE" -- \
  wc -l < /tmp/sink-output.txt | tr -d ' ')

echo "Lines in /tmp/sink-output.txt: $LINE_COUNT"

[ "$LINE_COUNT" -ge 20 ] || fail "Expected at least 20 lines in /tmp/sink-output.txt, found $LINE_COUNT. Wait for the connector to finish consuming all records."

# Verify record-1 and record-20 are present
kubectl exec "$CONNECT_POD" -n "$NAMESPACE" -- \
  grep -q "record-1" /tmp/sink-output.txt \
  || fail "record-1 not found in /tmp/sink-output.txt"

kubectl exec "$CONNECT_POD" -n "$NAMESPACE" -- \
  grep -q "record-20" /tmp/sink-output.txt \
  || fail "record-20 not found in /tmp/sink-output.txt"

echo ""
echo "==> FileStreamSinkConnector verified."
echo "    /tmp/sink-output.txt contains $LINE_COUNT lines including record-1 through record-20"
echo ""
echo 'KUBE{file_sink_connector_wrote_all_records}'
