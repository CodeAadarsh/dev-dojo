#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-kernel-pagecache"

echo "[*] Stopping and removing existing container if present..."
docker rm -f "$CONTAINER" 2>/dev/null || true

echo "[*] Launching $CONTAINER..."
docker run -d --privileged --name "$CONTAINER" ubuntu:24.04 sleep infinity

echo "[*] Installing python3..."
docker exec "$CONTAINER" bash -c "
  apt-get update -qq && apt-get install -y python3 -qq
"

echo "[*] Setting up page cache scenario..."
docker exec "$CONTAINER" bash -c "
  set -euo pipefail

  # Generate a large file to fill page cache (~150MB)
  dd if=/dev/urandom of=/opt/cache-bait.bin bs=1M count=150 status=none

  # Read it once to load it into page cache
  cat /opt/cache-bait.bin > /dev/null

  # Start a background python process that holds 30MB of anonymous memory
  python3 -c \"
import time, os
x = bytearray(30 * 1024 * 1024)
open('/run/app.pid', 'w').write(str(os.getpid()))
time.sleep(3600)
\" &

  # Wait for the PID file to appear
  for i in \$(seq 1 10); do
    [ -f /run/app.pid ] && break
    sleep 0.5
  done

  cat > /etc/dojo-memory-hint <<'HINT'
The system appears to be using ~180MB of memory, but the application only allocated 30MB.

Use these tools to understand what is really happening:
  free -h                          # overall memory overview
  cat /proc/meminfo                # detailed kernel memory counters
  cat /run/app.pid                 # get the application PID
  cat /proc/<pid>/status           # VmRSS, RssAnon, RssFile per process

Key fields in /proc/meminfo:
  MemTotal:   total RAM
  MemFree:    completely unused RAM
  MemAvailable: RAM available without swapping (includes reclaimable page cache)
  Cached:     page cache (file-backed memory the kernel can reclaim)
  Buffers:    block device I/O buffers

Key fields in /proc/<pid>/status:
  VmRSS:    total resident set size (anon + file + shared)
  RssAnon:  anonymous (heap/stack) pages — truly held by this process
  RssFile:  file-backed (mmap'd files, shared libs) — reclaimable
  RssShmem: shared memory pages

The flag is in /root/.dojo/psi-evidence.txt
HINT

  mkdir -p /root/.dojo
  printf 'KUBE{page_cache_is_not_your_app}' > /root/.dojo/psi-evidence.txt
"

echo ""
echo "===== Challenge 07: Page Cache Detective ====="
echo "Container: $CONTAINER"
echo ""
echo "Enter the container:"
echo "  docker exec -it $CONTAINER bash"
echo ""
echo "Then:"
echo "  free -h"
echo "  cat /etc/dojo-memory-hint"
echo "  cat /proc/meminfo"
echo "  PID=\$(cat /run/app.pid) && cat /proc/\$PID/status"
echo "  cat /root/.dojo/psi-evidence.txt"
echo ""
echo "Setup complete."
