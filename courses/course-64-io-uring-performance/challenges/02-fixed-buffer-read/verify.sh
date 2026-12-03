#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/02-fixed-buffer-read"
FLAG='KUBE{fixed_buffers_bypass_per_call_overhead}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -d "$WORK_DIR" ] \
  || fail "Work directory not found: $WORK_DIR — run setup.sh first"

[ -f "$WORK_DIR/main.c" ] \
  || fail "main.c not found — run setup.sh first"

[ -f "$WORK_DIR/test.txt" ] \
  || fail "test.txt not found — run setup.sh first"

# Check that liburing is available on the host (needed to compile)
if ! pkg-config --exists liburing 2>/dev/null && ! ldconfig -p 2>/dev/null | grep -q liburing; then
  # Try compiling inside docker if available
  if command -v docker >/dev/null 2>&1 && docker inspect dojo-uring-probe --format '{{.State.Running}}' 2>/dev/null | grep -q '^true$'; then
    docker cp "$WORK_DIR/main.c" dojo-uring-probe:/workspace/main.c
    docker exec dojo-uring-probe bash -c "cd /workspace && make 2>&1" \
      || fail "Compilation failed inside container — fix main.c"
    OUT=$(docker exec dojo-uring-probe bash -c "cd /workspace && ./solution $WORK_DIR/test.txt 2>&1" 2>&1 || true)
    # fall through to output check below (use docker path)
    BUILD_PASSED=docker
  else
    fail "liburing not found on host and no fallback container. Run setup.sh to get the Docker container or install liburing-dev."
  fi
else
  BUILD_PASSED=host
fi

if [ "${BUILD_PASSED:-host}" = "host" ]; then
  # Build on host
  cd "$WORK_DIR"
  make -s 2>&1 || fail "Compilation failed: run 'make' in $WORK_DIR to see errors"

  [ -x "$WORK_DIR/solution" ] \
    || fail "Binary 'solution' not found after make"

  # Run and capture output
  OUT=$("$WORK_DIR/solution" "$WORK_DIR/test.txt" 2>&1) \
    || fail "Program exited with error. Output: $OUT"
fi

# Check output contains READ_FIXED line
echo "$OUT" | grep -qE '^READ_FIXED: [0-9]+ bytes$' \
  || fail "Output does not contain 'READ_FIXED: N bytes'. Got: $OUT"

# Check that bytes read is > 0
BYTES=$(echo "$OUT" | grep -oE 'READ_FIXED: [0-9]+' | awk '{print $2}')
[ "${BYTES:-0}" -gt 0 ] \
  || fail "READ_FIXED showed 0 bytes read"

# Check file content is present in output
echo "$OUT" | grep -q "io_uring fixed buffer read challenge" \
  || fail "File contents not found in output — did you print the buffer after reading?"

echo "ok build succeeded"
echo "ok output contains 'READ_FIXED: $BYTES bytes'"
echo "ok file contents printed correctly"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
