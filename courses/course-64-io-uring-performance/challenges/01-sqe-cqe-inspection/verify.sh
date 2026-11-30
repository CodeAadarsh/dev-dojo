#!/usr/bin/env bash
set -uo pipefail

CONTAINER="dojo-uring-probe"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/01-sqe-cqe-inspection"
PROBE_FILE="$WORK_DIR/probe.txt"
FLAG='KUBE{sqe_cqe_rings_the_kernel_interface}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check container is running
docker inspect "$CONTAINER" --format '{{.State.Running}}' 2>/dev/null | grep -q '^true$' \
  || fail "Container '$CONTAINER' is not running — run setup.sh first"

# Check probe.txt exists on host (bind-mounted from container's /output)
[ -f "$PROBE_FILE" ] \
  || fail "probe.txt not found at $PROBE_FILE — run './probe > /output/probe.txt' inside the container"

# Check probe.txt is non-empty
[ -s "$PROBE_FILE" ] \
  || fail "probe.txt is empty — did your program produce output?"

# Check IORING_OP_READ (opcode 22) is listed as supported
grep -qE '^SUPPORTED: 22$' "$PROBE_FILE" \
  || fail "IORING_OP_READ (opcode 22) not found as 'SUPPORTED: 22' in probe.txt"

# Check at least 10 supported opcodes (a healthy kernel 5.15 supports 40+)
SUPPORTED_COUNT=$(grep -c '^SUPPORTED:' "$PROBE_FILE" 2>/dev/null || echo 0)
[ "$SUPPORTED_COUNT" -ge 10 ] \
  || fail "Only $SUPPORTED_COUNT supported ops found — expected 10+. Did you iterate all opcodes?"

echo "ok container '$CONTAINER' is running"
echo "ok probe.txt exists at $PROBE_FILE"
echo "ok IORING_OP_READ (opcode 22) is SUPPORTED"
echo "ok $SUPPORTED_COUNT supported opcodes listed"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
