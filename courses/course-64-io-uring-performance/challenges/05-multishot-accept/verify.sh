#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/05-multishot-accept"
FLAG='KUBE{multishot_accept_one_sqe_many_conns}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -d "$WORK_DIR" ]  || fail "Work directory not found — run setup.sh first"
[ -f "$WORK_DIR/main.c" ] || fail "main.c not found — run setup.sh first"

# Build
cd "$WORK_DIR"
make -s 2>&1 || fail "Compilation failed — run 'make' in $WORK_DIR to see errors"
[ -x "$WORK_DIR/server" ] || fail "Binary 'server' not found after make"

# Check kernel supports multishot accept (5.19+)
# We try to run the server and if it immediately fails with EINVAL we give a helpful message
# Kill any stale server
pkill -f "$WORK_DIR/server" 2>/dev/null || true
sleep 0.2

# Start the server in background, capture output
SERVER_OUT_FILE=$(mktemp)
"$WORK_DIR/server" > "$SERVER_OUT_FILE" 2>&1 &
SERVER_PID=$!
sleep 0.5

# Check server is still running (not crashed on startup)
if ! kill -0 "$SERVER_PID" 2>/dev/null; then
  SERVER_OUT=$(cat "$SERVER_OUT_FILE")
  rm -f "$SERVER_OUT_FILE"
  fail "Server crashed on startup. Output: $SERVER_OUT"
fi

# Check the server is listening
if ! curl -s --connect-timeout 2 http://localhost:9080/ >/dev/null 2>&1; then
  kill "$SERVER_PID" 2>/dev/null || true
  fail "Server not responding on port 9080"
fi

# Send 5 connections
FAILURES=0
for i in $(seq 1 5); do
  RESP=$(curl -s --connect-timeout 3 --max-time 5 http://localhost:9080/ 2>/dev/null) || { FAILURES=$((FAILURES+1)); continue; }
  if [ "$RESP" != "OK" ]; then
    FAILURES=$((FAILURES+1))
  fi
done

# Wait for server to exit (it exits after 5 connections)
wait "$SERVER_PID" 2>/dev/null || true

SERVER_OUT=$(cat "$SERVER_OUT_FILE")
rm -f "$SERVER_OUT_FILE"

[ "$FAILURES" -eq 0 ] \
  || fail "$FAILURES of 5 curl requests failed or got wrong response"

echo "$SERVER_OUT" | grep -q "MULTISHOT_OK: served=5" \
  || fail "Server did not print 'MULTISHOT_OK: served=5'. Output: $SERVER_OUT"

echo "ok build succeeded"
echo "ok server started on port 9080"
echo "ok 5/5 curl requests returned 'OK'"
echo "ok server printed 'MULTISHOT_OK: served=5'"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
