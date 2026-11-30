#!/usr/bin/env bash
set -uo pipefail

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

echo "=== Verifier: Scheduler Starvation ==="
echo ""

# Check container exists and is running
echo "[1/4] Checking container is running..."
docker inspect dojo-kernel-sched > /dev/null 2>&1 || \
  fail "Container dojo-kernel-sched does not exist. Run setup.sh first."

RUNNING=$(docker inspect -f '{{.State.Running}}' dojo-kernel-sched 2>/dev/null)
[ "$RUNNING" = "true" ] || fail "Container dojo-kernel-sched is not running."

echo "      PASS: container is running"

# Check hog weight is reduced to <= 200
echo "[2/4] Checking dojo-sched-hog cpu.weight..."
HOG_WEIGHT=$(docker exec dojo-kernel-sched cat /sys/fs/cgroup/dojo-sched-hog/cpu.weight 2>/dev/null) || \
  fail "Cannot read /sys/fs/cgroup/dojo-sched-hog/cpu.weight"

[ "$HOG_WEIGHT" -le 200 ] || \
  fail "dojo-sched-hog cpu.weight is $HOG_WEIGHT — must be <= 200. Current value is too high."

echo "      PASS: dojo-sched-hog cpu.weight = $HOG_WEIGHT (<= 200)"

# Check victim weight is not degraded
echo "[3/4] Checking dojo-sched-victim cpu.weight..."
VICTIM_WEIGHT=$(docker exec dojo-kernel-sched cat /sys/fs/cgroup/dojo-sched-victim/cpu.weight 2>/dev/null) || \
  fail "Cannot read /sys/fs/cgroup/dojo-sched-victim/cpu.weight"

[ "$VICTIM_WEIGHT" -ge 100 ] || \
  fail "dojo-sched-victim cpu.weight is $VICTIM_WEIGHT — must be >= 100. Do not reduce the victim."

echo "      PASS: dojo-sched-victim cpu.weight = $VICTIM_WEIGHT (>= 100)"

# Check ratio is <= 2:1 (hog should get at most 2x victim's share)
echo "      Checking weight ratio..."
RATIO=$((HOG_WEIGHT * 100 / VICTIM_WEIGHT))

[ "$RATIO" -le 200 ] || \
  fail "Weight ratio is ${HOG_WEIGHT}:${VICTIM_WEIGHT} (${RATIO}% — over 2:1). Reduce hog weight or raise victim weight."

echo "      PASS: weight ratio ${HOG_WEIGHT}:${VICTIM_WEIGHT} is within 2:1"

# Check cpu.max is explicitly set on the hog (not the default unlimited)
echo "[4/4] Checking dojo-sched-hog cpu.max is set..."
HOG_CPU_MAX=$(docker exec dojo-kernel-sched cat /sys/fs/cgroup/dojo-sched-hog/cpu.max 2>/dev/null) || \
  fail "Cannot read /sys/fs/cgroup/dojo-sched-hog/cpu.max"

[ "$HOG_CPU_MAX" = "max 100000" ] && \
  fail "No cpu.max quota on dojo-sched-hog (still 'max 100000'). Set a quota: echo '50000 100000' > /sys/fs/cgroup/dojo-sched-hog/cpu.max"

echo "      PASS: dojo-sched-hog cpu.max = '$HOG_CPU_MAX' (quota set)"
echo ""
echo "All checks passed!"
echo ""
echo "Flag: KUBE{cpu_weight_tames_the_hog}"
