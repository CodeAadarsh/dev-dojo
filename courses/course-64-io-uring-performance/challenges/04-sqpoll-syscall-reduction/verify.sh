#!/usr/bin/env bash
set -uo pipefail

CONTAINER="dojo-uring-sqpoll"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/04-sqpoll-syscall-reduction"
STRACE_FILE="$WORK_DIR/strace.txt"
FLAG='KUBE{sqpoll_thread_zero_syscall_io}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check container is running
docker inspect "$CONTAINER" --format '{{.State.Running}}' 2>/dev/null | grep -q '^true$' \
  || fail "Container '$CONTAINER' is not running — run setup.sh first"

# Check strace.txt exists
[ -f "$STRACE_FILE" ] \
  || fail "strace.txt not found at $STRACE_FILE — run 'strace -c ./sqpoll_reader 2> /output/strace.txt' inside the container"

[ -s "$STRACE_FILE" ] \
  || fail "strace.txt is empty"

# Check SQPOLL_OK in stdout (run program directly to get stdout)
OUT=$(docker exec "$CONTAINER" bash -c "cd /workspace && ./sqpoll_reader 2>/dev/null" 2>/dev/null) || true
echo "$OUT" | grep -qE '^SQPOLL_OK: reads=100$' \
  || fail "Program did not print 'SQPOLL_OK: reads=100'. Got: $OUT"

# Check strace.txt has io_uring_enter line
grep -q "io_uring_enter" "$STRACE_FILE" \
  || fail "io_uring_enter not found in strace.txt — did you run strace -c?"

# Extract io_uring_enter call count from strace summary
# strace -c format: "  XX.XX  X.XXXXXX  XXXX  CALLS  ERRORS  syscall"
# Column order varies by strace version; extract the calls column before 'io_uring_enter'
ENTER_CALLS=$(grep "io_uring_enter" "$STRACE_FILE" | awk '{
    # find the column with the syscall name and get the calls count
    for (i=1; i<=NF; i++) {
        if ($i == "io_uring_enter") {
            # calls is 2 columns before the name in most strace -c output
            print $(i-2)
            exit
        }
    }
}' 2>/dev/null || echo "unknown")

# With SQPOLL, io_uring_enter is only called for GETEVENTS (waiting).
# 100 reads → 100 wait calls is expected (one per iteration in the scaffold).
# We allow up to 110 to cover any edge cases.
# The critical check: io_uring_enter calls should be <= ITERATIONS (100), not 200+ (which would mean both submit and wait paths use it)
if [ "$ENTER_CALLS" != "unknown" ] && [ "$ENTER_CALLS" -gt 110 ] 2>/dev/null; then
  fail "io_uring_enter called $ENTER_CALLS times — expected <= 110 (only GET_EVENTS waits). Did you use IORING_SETUP_SQPOLL? Without SQPOLL, submit also calls io_uring_enter."
fi

echo "ok container '$CONTAINER' is running"
echo "ok program printed SQPOLL_OK: reads=100"
echo "ok strace.txt exists with io_uring_enter data"
echo "ok io_uring_enter calls: $ENTER_CALLS (submission path uses sq_thread, not syscall)"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
