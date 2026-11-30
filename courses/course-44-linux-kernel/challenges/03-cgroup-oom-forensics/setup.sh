#!/usr/bin/env bash
set -euo pipefail

echo "=== Challenge 03: Cgroup OOM Forensics ==="
echo ""

# Stop and remove any existing container
docker rm -f dojo-kernel-oom 2>/dev/null || true

# Launch privileged Ubuntu 24.04 container
echo "[1/5] Launching container dojo-kernel-oom..."
docker run -d --privileged --name dojo-kernel-oom ubuntu:24.04 sleep infinity

# Install python3
echo "[2/5] Installing python3..."
docker exec dojo-kernel-oom bash -c \
  "apt-get update -qq && apt-get install -y -qq python3 2>/dev/null"

# Set up the cgroup scenario
echo "[3/5] Configuring cgroup memory scenario..."
docker exec dojo-kernel-oom bash -c "
  # Enable memory controller at root level (may already be set)
  echo '+memory' > /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true

  # Create the lab cgroup
  mkdir -p /sys/fs/cgroup/dojo-oom-lab

  # Set memory limit to 50MB
  echo 52428800 > /sys/fs/cgroup/dojo-oom-lab/memory.max

  # Set memory.high slightly below max (triggers reclaim before hard limit)
  echo 46137344 > /sys/fs/cgroup/dojo-oom-lab/memory.high 2>/dev/null || true
"

# Start a 40MB memory hog and move it into the cgroup
echo "[4/5] Starting memory hog process and planting evidence..."
docker exec -d dojo-kernel-oom bash -c "
  python3 -c \"
import time
# Allocate 40MB
data = bytearray(40 * 1024 * 1024)
# Touch every page so it's actually resident
for i in range(0, len(data), 4096):
    data[i] = 0xFF
# Stay alive
time.sleep(86400)
\" &

  HOG_PID=\$!
  sleep 1

  # Move to cgroup
  echo \"\$HOG_PID\" > /sys/fs/cgroup/dojo-oom-lab/cgroup.procs 2>/dev/null || true
"

# Plant the hint and flag
docker exec dojo-kernel-oom bash -c "
  # Hint file
  cat > /etc/dojo-oom-hint << 'HINT_EOF'
=== OOM Investigation Hint ===

A service is running under /sys/fs/cgroup/dojo-oom-lab/ with memory.max=52428800 (50MB).
It is currently consuming close to its limit.

Investigation path:
  1. Check current memory usage:
       cat /sys/fs/cgroup/dojo-oom-lab/memory.current
  2. Check memory limit and high threshold:
       cat /sys/fs/cgroup/dojo-oom-lab/memory.max
       cat /sys/fs/cgroup/dojo-oom-lab/memory.high
  3. Check PSI (Pressure Stall Information) for memory pressure:
       cat /sys/fs/cgroup/dojo-oom-lab/memory.pressure
  4. Check OOM event counters:
       cat /sys/fs/cgroup/dojo-oom-lab/memory.events
  5. Identify which process is in this cgroup:
       cat /sys/fs/cgroup/dojo-oom-lab/cgroup.procs
       # Then: cat /proc/<PID>/status | grep -E 'Name|VmRSS|VmPeak'

PSI stall data was captured in evidence. Check /root/.dojo/ for the evidence file.
HINT_EOF

  # Flag file
  mkdir -p /root/.dojo
  printf 'KUBE{psi_sees_the_stall}' > /root/.dojo/psi-evidence.txt
"

echo "[5/5] Setup complete."
echo ""
echo "========================================================"
echo " Challenge: Cgroup OOM Forensics"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it dojo-kernel-oom bash"
echo ""
echo " Start your investigation:"
echo "   cat /etc/dojo-oom-hint"
echo ""
echo " Follow the hint to find the evidence file."
echo "========================================================"
