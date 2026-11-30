#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/06-io-uring-vs-epoll"
RESULT_FILE="$WORK_DIR/result.json"
FLAG='KUBE{io_uring_beats_epoll_at_scale}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -d "$WORK_DIR" ] \
  || fail "Work directory not found — run setup.sh first"

[ -f "$RESULT_FILE" ] \
  || fail "result.json not found at $RESULT_FILE — run the benchmark steps from brief.md"

[ -s "$RESULT_FILE" ] \
  || fail "result.json is empty"

# Parse JSON: require both fields
# Use python3 for JSON parsing (available on most systems)
if command -v python3 >/dev/null 2>&1; then
  PARSE_OUT=$(python3 -c "
import json, sys
with open('$RESULT_FILE') as f:
    d = json.load(f)
epoll = d.get('epoll_req_per_sec')
uring = d.get('io_uring_req_per_sec')
if epoll is None:
    sys.exit('missing epoll_req_per_sec field')
if uring is None:
    sys.exit('missing io_uring_req_per_sec field')
print(f'epoll={epoll}')
print(f'uring={uring}')
" 2>&1) || fail "result.json parse error: $PARSE_OUT"
elif command -v jq >/dev/null 2>&1; then
  EPOLL_RPS=$(jq -r '.epoll_req_per_sec // empty' "$RESULT_FILE" 2>/dev/null)
  URING_RPS=$(jq -r '.io_uring_req_per_sec // empty' "$RESULT_FILE" 2>/dev/null)
  [ -n "$EPOLL_RPS" ] || fail "epoll_req_per_sec missing from result.json"
  [ -n "$URING_RPS" ] || fail "io_uring_req_per_sec missing from result.json"
  PARSE_OUT="epoll=$EPOLL_RPS
uring=$URING_RPS"
else
  fail "python3 or jq required to parse result.json"
fi

EPOLL_RPS=$(echo "$PARSE_OUT" | grep '^epoll=' | cut -d= -f2)
URING_RPS=$(echo "$PARSE_OUT"  | grep '^uring=' | cut -d= -f2)

# Sanity: both > 100 req/s
python3 -c "
e,u = float('$EPOLL_RPS'), float('$URING_RPS')
assert e > 100, f'epoll_req_per_sec too low: {e}'
assert u > 100, f'io_uring_req_per_sec too low: {u}'
assert u >= e,  f'io_uring ({u:.0f}) should be >= epoll ({e:.0f})'
" 2>/dev/null \
  || fail "Benchmark values invalid: epoll=$EPOLL_RPS io_uring=$URING_RPS. Ensure io_uring >= epoll and both > 100."

echo "ok result.json found"
echo "ok epoll_req_per_sec: $EPOLL_RPS"
echo "ok io_uring_req_per_sec: $URING_RPS"
echo "ok io_uring >= epoll throughput"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
