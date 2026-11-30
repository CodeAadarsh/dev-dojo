#!/usr/bin/env bash
set -euo pipefail

echo "=== Challenge 02: Build a Container by Hand ==="
echo ""

# Stop and remove any existing container
docker rm -f dojo-kernel-container 2>/dev/null || true

# Launch privileged Ubuntu 24.04 container
echo "[1/5] Launching container dojo-kernel-container..."
docker run -d --privileged --name dojo-kernel-container ubuntu:24.04 sleep infinity

# Install required tools
echo "[2/5] Installing util-linux, iproute2, busybox-static..."
docker exec dojo-kernel-container bash -c \
  "apt-get update -qq && apt-get install -y -qq util-linux iproute2 busybox-static 2>/dev/null"

# Build a minimal rootfs
echo "[3/5] Building minimal rootfs at /opt/dojo-rootfs..."
docker exec dojo-kernel-container bash -c "
  mkdir -p /opt/dojo-rootfs/{bin,sbin,lib,lib64,proc,sys,dev,tmp,etc,old_root}
  cp /bin/busybox /opt/dojo-rootfs/bin/busybox
  ln -sf busybox /opt/dojo-rootfs/bin/sh
  ln -sf busybox /opt/dojo-rootfs/bin/ls
  ln -sf busybox /opt/dojo-rootfs/bin/cat
  ln -sf busybox /opt/dojo-rootfs/bin/echo
  ln -sf busybox /opt/dojo-rootfs/bin/hostname
  echo 'dojo-container' > /opt/dojo-rootfs/etc/hostname
  chmod 1777 /opt/dojo-rootfs/tmp
"

# Create the mission file
echo "[4/5] Creating mission file..."
docker exec dojo-kernel-container bash -c "mkdir -p /opt/challenge"
docker exec dojo-kernel-container bash -c "cat > /opt/challenge/MISSION.txt << 'MISSION_EOF'
=== MISSION: Build a Container by Hand ===

You are inside a privileged Linux host. Build a container from scratch using
only kernel primitives — no Docker, no runc, no containerd.

A minimal rootfs is ready at /opt/dojo-rootfs (busybox + dirs).

STEP 1 — New namespaces with unshare
  Create a process that has its own: mnt, pid, net, uts namespaces.

  unshare --mount --pid --net --uts --fork --mount-proc /bin/bash

  Inside that shell, check: ls -la /proc/self/ns/

STEP 2 — Mount the rootfs
  From INSIDE the unshare shell, bind-mount the rootfs:

  mount --bind /opt/dojo-rootfs /opt/dojo-rootfs

STEP 3 — pivot_root (not chroot)
  cd /opt/dojo-rootfs
  mkdir -p old_root
  pivot_root . old_root
  cd /
  umount -l /old_root
  rmdir /old_root

  Now your process has a new filesystem root!

STEP 4 — Cgroup v2 cpu limit (from OUTSIDE, in a separate terminal)
  Open another terminal into the host:
    docker exec -it dojo-kernel-container bash

  Create the cgroup and find the PID of your unshare shell:
    mkdir -p /sys/fs/cgroup/dojo-container
    echo "+cpu" >> /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true
    echo <PID_OF_YOUR_UNSHARE_PROCESS> > /sys/fs/cgroup/dojo-container/cgroup.procs
    echo "50000 100000" > /sys/fs/cgroup/dojo-container/cpu.max

  This caps the cgroup at 50ms per 100ms period = 50% of one CPU.

STEP 5 — Verify
  From your Mac (outside the container), run:
    bash courses/course-44-linux-kernel/challenges/02-build-a-container-by-hand/verify.sh

WHAT verify.sh CHECKS:
  1. Container dojo-kernel-container is running
  2. Multiple PID namespaces exist (your unshare created a new one)
  3. /sys/fs/cgroup/dojo-container/ exists
  4. cpu.max is NOT "max 100000" (meaning you set a real limit)

Good luck. This is what runc does in ~3000 lines of Go.
MISSION_EOF"

echo "[5/5] Setup complete."
echo ""
echo "========================================================"
echo " Challenge: Build a Container by Hand"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it dojo-kernel-container bash"
echo ""
echo " Read your mission:"
echo "   cat /opt/challenge/MISSION.txt"
echo ""
echo " When done, verify from your Mac:"
echo "   bash courses/course-44-linux-kernel/challenges/02-build-a-container-by-hand/verify.sh"
echo "========================================================"
