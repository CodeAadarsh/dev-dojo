#!/usr/bin/env bash
set -uo pipefail

CONTAINER="dojo-uring-glommio"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/07-glommio-thread-per-core"
FLAG='KUBE{glommio_thread_per_core_no_sharing}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check container is running
docker inspect "$CONTAINER" --format '{{.State.Running}}' 2>/dev/null | grep -q '^true$' \
  || fail "Container '$CONTAINER' is not running — run setup.sh first"

[ -d "$WORK_DIR" ] || fail "Work directory not found — run setup.sh first"
[ -f "$WORK_DIR/src/lib.rs" ]  || fail "src/lib.rs not found — run setup.sh first"
[ -f "$WORK_DIR/src/main.rs" ] || fail "src/main.rs not found — run setup.sh first"

# Run cargo test inside container
echo "Running cargo test inside container (this may take a moment)..."
TEST_OUT=$(docker exec "$CONTAINER" bash -c "cd /workspace && cargo test 2>&1") || {
  echo "$TEST_OUT" | tail -30
  fail "cargo test failed — see output above"
}

# Check for test pass
echo "$TEST_OUT" | grep -qE "(test .* ok|GLOMMIO_TEST_OK|test result: ok)" \
  || fail "Tests did not pass. cargo test output: $(echo "$TEST_OUT" | tail -20)"

# Check GLOMMIO_OK appeared (server printed it after serving connections)
echo "$TEST_OUT" | grep -qE "(GLOMMIO_OK: served=|GLOMMIO_TEST_OK)" \
  || fail "Server did not print GLOMMIO_OK — did you implement run_server correctly?"

echo "ok container is running"
echo "ok cargo test passed"
echo "ok server handled all test requests"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
