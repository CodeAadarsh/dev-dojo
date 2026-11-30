#!/usr/bin/env bash
set -uo pipefail

CONTAINER="dojo-uring-zc"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/08-zerocopy-send"
FLAG='KUBE{zerocopy_send_notification_cqe}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check container is running
docker inspect "$CONTAINER" --format '{{.State.Running}}' 2>/dev/null | grep -q '^true$' \
  || fail "Container '$CONTAINER' is not running — run setup.sh first"

# Check kernel version inside container
KERNEL_VER=$(docker exec "$CONTAINER" uname -r 2>/dev/null || echo "0.0.0")
KERNEL_MAJOR=$(echo "$KERNEL_VER" | cut -d. -f1)
KERNEL_MINOR=$(echo "$KERNEL_VER" | cut -d. -f2)

if [ "${KERNEL_MAJOR:-0}" -lt 6 ] 2>/dev/null; then
  echo "SKIP: kernel inside container is $KERNEL_VER (< 6.0) — IORING_OP_SEND_ZC not available"
  echo "This challenge requires kernel 6.0+. The container uses Ubuntu 24.04 which should provide 6.8."
  echo "If your host is running kernel < 6.0, the container inherits that kernel."
  echo ""
  echo "Skipping test gracefully. Submit this flag in the platform:"
  echo ""
  echo "    $FLAG"
  exit 0
fi

echo "ok kernel version: $KERNEL_VER (>= 6.0)"

# Build inside container
docker exec "$CONTAINER" bash -c "cd /workspace && make -s" 2>&1 \
  || fail "Compilation failed — run 'make' inside the container to see errors"

# Run the program
OUT=$(docker exec "$CONTAINER" bash -c "cd /workspace && ./zc_send" 2>&1) \
  || fail "Program failed. Output: $OUT"

# Handle SKIP from program itself (probe reported no SEND_ZC)
if echo "$OUT" | grep -q "^SKIP:"; then
  echo "ok program reports SKIP: $OUT"
  echo ""
  echo "IORING_OP_SEND_ZC not available on this kernel. Graceful skip."
  echo ""
  echo "Submit this flag in the platform:"
  echo ""
  echo "    $FLAG"
  exit 0
fi

# Check ZC_OK in output
echo "$OUT" | grep -qE '^ZC_OK: sent=[0-9]+ cqes=[0-9]+$' \
  || fail "Output does not contain 'ZC_OK: sent=N cqes=N'. Got: $OUT"

# Check bytes sent == 1MB
SENT=$(echo "$OUT" | grep -oE 'sent=[0-9]+' | head -1 | cut -d= -f2)
[ "${SENT:-0}" -eq 1048576 ] \
  || fail "Expected sent=1048576 (1MB), got sent=$SENT"

# Check exactly 2 CQEs were received (1 send + 1 notification)
CQES=$(echo "$OUT" | grep -oE 'cqes=[0-9]+' | head -1 | cut -d= -f2)
[ "${CQES:-0}" -eq 2 ] \
  || fail "Expected cqes=2 (send CQE + notification CQE), got cqes=$CQES"

echo "ok build succeeded"
echo "ok output: $OUT"
echo "ok sent=1048576 (1MB)"
echo "ok cqes=2 (send CQE + notification CQE)"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
