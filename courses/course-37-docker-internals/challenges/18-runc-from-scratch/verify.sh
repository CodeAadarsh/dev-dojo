#!/usr/bin/env bash
set -uo pipefail

CONTAINER="dojo-runc"
FLAG="KUBE{runc_needs_only_a_bundle}"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

echo "==> Verifying: 18-runc-from-scratch"

# Check 1: dojo-runc container is running
RUNNING=$(docker inspect "$CONTAINER" --format '{{.State.Running}}' 2>/dev/null || echo "false")
[ "$RUNNING" = "true" ] || fail "Container '${CONTAINER}' is not running. Run setup.sh first."
echo "    [OK] Container ${CONTAINER} is running"

# Check 2: runc is installed inside the container
docker exec "$CONTAINER" which runc >/dev/null 2>&1 \
  || fail "runc is not installed inside ${CONTAINER}. Re-run setup.sh."
echo "    [OK] runc is present inside the container"

# Check 3: runc list shows dojo-payload
RUNC_LIST=$(docker exec "$CONTAINER" runc list 2>/dev/null || echo "")
echo "$RUNC_LIST" | grep -q "dojo-payload" \
  || fail "No container named 'dojo-payload' found in 'runc list'. Run: docker exec -it ${CONTAINER} bash, then: cd /bundle && runc run dojo-payload"
echo "    [OK] runc list shows container 'dojo-payload'"

# Check 4: container status is 'stopped' or 'running' (not 'created' only)
RUNC_STATUS=$(docker exec "$CONTAINER" runc list 2>/dev/null | grep "dojo-payload" | awk '{print $3}' || echo "")
[ "$RUNC_STATUS" = "stopped" ] || [ "$RUNC_STATUS" = "running" ] \
  || fail "Container 'dojo-payload' has status '${RUNC_STATUS}' — expected 'stopped' or 'running'. The container process must have actually executed."
echo "    [OK] dojo-payload status: ${RUNC_STATUS}"

# Check 5: marker file exists
MARKER=$(docker exec "$CONTAINER" test -f /bundle/rootfs/dojo-marker && echo "yes" || echo "no")
[ "$MARKER" = "yes" ] \
  || fail "Marker file /bundle/rootfs/dojo-marker not found inside ${CONTAINER}. Your config.json process must write it: sh -c 'echo dojo-was-here > /dojo-marker'"
echo "    [OK] Marker file /bundle/rootfs/dojo-marker exists"

MARKER_CONTENT=$(docker exec "$CONTAINER" cat /bundle/rootfs/dojo-marker 2>/dev/null | tr -d '\n' || echo "")
echo "    [OK] Marker content: ${MARKER_CONTENT}"

echo ""
echo "    Flag: ${FLAG}"
