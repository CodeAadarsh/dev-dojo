#!/usr/bin/env bash
set -uo pipefail

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

echo "=== Verifier: Build a Container by Hand ==="
echo ""

# Check container exists and is running
echo "[1/4] Checking container is running..."
docker inspect dojo-kernel-container > /dev/null 2>&1 || fail "Container dojo-kernel-container does not exist. Run setup.sh first."

RUNNING=$(docker inspect -f '{{.State.Running}}' dojo-kernel-container 2>/dev/null)
[ "$RUNNING" = "true" ] || fail "Container dojo-kernel-container is not running."

echo "      PASS: container is running"

# Check multiple PID namespaces exist (unshare --pid creates a new one)
echo "[2/4] Checking for multiple PID namespaces..."
NS_COUNT=$(docker exec dojo-kernel-container bash -c \
  "ls -la /proc/*/ns/pid 2>/dev/null | awk '{print \$NF}' | grep -v '^$' | sort -u | wc -l" 2>/dev/null || echo "0")

[ "$NS_COUNT" -gt 1 ] || fail "Only one PID namespace found ($NS_COUNT unique). Run: unshare --mount --pid --net --uts --fork --mount-proc /bin/sh inside the container."

echo "      PASS: found $NS_COUNT distinct PID namespaces (unshare worked)"

# Check the cgroup was created
echo "[3/4] Checking /sys/fs/cgroup/dojo-container/ exists..."
docker exec dojo-kernel-container bash -c "ls /sys/fs/cgroup/dojo-container/ > /dev/null 2>&1" || \
  fail "Cgroup /sys/fs/cgroup/dojo-container/ does not exist. Create it: mkdir -p /sys/fs/cgroup/dojo-container"

echo "      PASS: cgroup directory exists"

# Check cpu.max is not the default "max 100000"
echo "[4/4] Checking cpu.max is set to a real limit..."
HOG_CPU_MAX=$(docker exec dojo-kernel-container bash -c \
  "cat /sys/fs/cgroup/dojo-container/cpu.max 2>/dev/null" || echo "max 100000")

[ "$HOG_CPU_MAX" = "max 100000" ] && \
  fail "cpu.max is still 'max 100000' (unlimited). Set a quota: echo '50000 100000' > /sys/fs/cgroup/dojo-container/cpu.max"

echo "      PASS: cpu.max = '$HOG_CPU_MAX' (not unlimited)"
echo ""
echo "All checks passed!"
echo ""
echo "Flag: KUBE{pivot_root_is_the_real_chroot}"
