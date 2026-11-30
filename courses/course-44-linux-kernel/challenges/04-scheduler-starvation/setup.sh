#!/usr/bin/env bash
set -euo pipefail

echo "=== Challenge 04: Scheduler Starvation ==="
echo ""

# Stop and remove any existing container
docker rm -f dojo-kernel-sched 2>/dev/null || true

# Launch privileged Ubuntu 24.04 container
echo "[1/4] Launching container dojo-kernel-sched..."
docker run -d --privileged --name dojo-kernel-sched ubuntu:24.04 sleep infinity

# Configure the cgroup scenario inside the container
echo "[2/4] Setting up scheduler cgroups..."
docker exec dojo-kernel-sched bash -c "
  # Enable cpu controller
  echo '+cpu' > /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true

  # Create the hog cgroup with an unfairly high weight
  mkdir -p /sys/fs/cgroup/dojo-sched-hog
  echo 800 > /sys/fs/cgroup/dojo-sched-hog/cpu.weight

  # Create the victim cgroup with a low weight
  mkdir -p /sys/fs/cgroup/dojo-sched-victim
  echo 100 > /sys/fs/cgroup/dojo-sched-victim/cpu.weight
"

# Create the README
echo "[3/4] Writing scenario README..."
docker exec dojo-kernel-sched bash -c "
  mkdir -p /opt/challenge
  cat > /opt/challenge/README.txt << 'README_EOF'
=== SCENARIO: Scheduler Starvation ===

A batch job ('dojo-sched-hog') and your API server ('dojo-sched-victim') are running
on the same node and competing for CPU.

CURRENT CONFIGURATION:
  dojo-sched-hog    cpu.weight = 800   (gets 8x more CPU time than victim)
  dojo-sched-victim cpu.weight = 100   (starving)

The hog is saturating the CPU. Your API server is getting < 11% of CPU time.
P99 latency has spiked to 4 seconds. The incident channel is on fire.

YOUR TASK:
  Fix both cgroups so that:
    1. The weight ratio between hog and victim is at most 2:1
       (meaning hog cpu.weight <= 2 * victim cpu.weight)
    2. The hog has an explicit cpu.max quota set (not 'max 100000')
       A good value: '50000 100000' = 50% of one CPU per 100ms period

CGROUP PATHS:
  /sys/fs/cgroup/dojo-sched-hog/
  /sys/fs/cgroup/dojo-sched-victim/

RELEVANT FILES:
  cpu.weight    — proportional share weight (default 100)
  cpu.max       — 'quota period' in microseconds ('max 100000' = unlimited)
  cpu.stat      — usage_usec, throttled_usec, nr_throttled

EXAMPLE FIX (one approach — many solutions are valid):
  # Reduce hog weight
  echo 100 > /sys/fs/cgroup/dojo-sched-hog/cpu.weight
  # Raise victim weight (optional)
  echo 100 > /sys/fs/cgroup/dojo-sched-victim/cpu.weight
  # Cap the hog with cpu.max
  echo '50000 100000' > /sys/fs/cgroup/dojo-sched-hog/cpu.max

VERIFY:
  From your Mac, run:
    bash courses/course-44-linux-kernel/challenges/04-scheduler-starvation/verify.sh
README_EOF
"

echo "[4/4] Setup complete."
echo ""
echo "========================================================"
echo " Challenge: Scheduler Starvation"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it dojo-kernel-sched bash"
echo ""
echo " Read the scenario:"
echo "   cat /opt/challenge/README.txt"
echo ""
echo " When done, verify from your Mac:"
echo "   bash courses/course-44-linux-kernel/challenges/04-scheduler-starvation/verify.sh"
echo "========================================================"
