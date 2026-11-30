#!/usr/bin/env bash
set -uo pipefail

CONTAINER="dojo-kernel-ebpf"

fail() {
  echo "[FAIL] $1"
  exit 1
}

echo "[*] Verifying challenge 08: eBPF Syscall Counter..."

# Check container is running
docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null | grep -q true \
  || fail "Container $CONTAINER is not running. Run setup.sh first."

# Check solution file exists
docker exec "$CONTAINER" test -f /opt/solution.bt \
  || fail "Solution not found at /opt/solution.bt inside the container. Create it and try again."
echo "[OK] /opt/solution.bt exists"

# Clean up any previous output
docker exec "$CONTAINER" bash -c "rm -f /tmp/bpf-out.txt"

echo "[*] Running bpftrace solution against the workload (this takes ~12 seconds)..."

# Run bpftrace in background, trigger the workload 3 times, then wait
docker exec "$CONTAINER" bash -c "
  bpftrace /opt/solution.bt > /tmp/bpf-out.txt 2>&1 &
  BPF_PID=\$!
  sleep 1
  bash /opt/workload.sh
  bash /opt/workload.sh
  bash /opt/workload.sh
  wait \$BPF_PID || true
" || true

# Give it a moment to flush
sleep 1

# Get output
OUTPUT=$(docker exec "$CONTAINER" cat /tmp/bpf-out.txt 2>/dev/null || true)

[ -n "$OUTPUT" ] \
  || fail "bpftrace produced no output — check /tmp/bpf-out.txt inside the container for errors."
echo "[OK] bpftrace produced output"

# Check for at least 3 lines
LINE_COUNT=$(echo "$OUTPUT" | wc -l | tr -d ' ')
[ "$LINE_COUNT" -ge 3 ] \
  || fail "Expected at least 3 lines of output, got $LINE_COUNT. Check that your script counts and prints the map."
echo "[OK] Output has $LINE_COUNT lines"

# Check for numeric data (count values)
echo "$OUTPUT" | grep -qE '[0-9]+' \
  || fail "Output does not contain numeric count data. Make sure your script prints the @counts map."
echo "[OK] Output contains count data"

echo ""
echo "All checks passed!"
echo "Flag: KUBE{bpftrace_counts_every_execve}"
