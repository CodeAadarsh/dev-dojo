#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-uring-probe"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/01-sqe-cqe-inspection"
OUTPUT_DIR="$WORK_DIR"

echo "=== Challenge 01: SQE/CQE Inspection ==="
echo ""

# Stop any existing container
docker rm -f "$CONTAINER" 2>/dev/null || true

# Create output directory on the host
mkdir -p "$OUTPUT_DIR"

# Launch privileged Ubuntu 22.04 container with bind mount
echo "[1/4] Launching container $CONTAINER..."
docker run -d \
  --privileged \
  --name "$CONTAINER" \
  -v "$OUTPUT_DIR":/output \
  ubuntu:22.04 \
  sleep infinity

# Install build tools and liburing
echo "[2/4] Installing liburing-dev, gcc, make..."
docker exec "$CONTAINER" bash -c "
  apt-get update -qq 2>/dev/null
  apt-get install -y -qq gcc make liburing-dev 2>/dev/null
  echo 'Build tools installed'
"

# Create workspace with scaffold
echo "[3/4] Creating scaffold in /workspace/..."
docker exec "$CONTAINER" bash -c "mkdir -p /workspace"

docker exec "$CONTAINER" bash -c "cat > /workspace/main.c << 'CEOF'
#include <stdio.h>
#include <stdlib.h>
#include <liburing.h>

int main(void) {
    struct io_uring ring;

    /* TODO: initialise the io_uring with 8 entries, flags=0 */
    /* Hint: io_uring_queue_init(entries, &ring, flags) */

    /* TODO: get the probe */
    /* Hint: struct io_uring_probe *probe = io_uring_get_probe_ring(&ring); */
    /* Check probe != NULL */

    /* TODO: iterate ops 0 .. probe->last_op
       For each op where io_uring_opcode_supported(probe, op) is true,
       print:  SUPPORTED: <op_number>
       Example output line:  SUPPORTED: 22  */

    /* TODO: free the probe: io_uring_free_probe(probe) */
    /* TODO: clean up the ring: io_uring_queue_exit(&ring) */

    return 0;
}
CEOF"

docker exec "$CONTAINER" bash -c "cat > /workspace/Makefile << 'MEOF'
CC      = gcc
CFLAGS  = -O2 -Wall -Wextra
LDFLAGS = -luring

probe: main.c
	\$(CC) \$(CFLAGS) -o probe main.c \$(LDFLAGS)

clean:
	rm -f probe
MEOF"

echo "[4/4] Setup complete."
echo ""
echo "========================================================"
echo " Challenge 01: SQE/CQE Inspection"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it $CONTAINER bash"
echo ""
echo " Inside the container:"
echo "   cd /workspace"
echo "   # Edit main.c — fill in the four TODOs"
echo "   make"
echo "   ./probe > /output/probe.txt"
echo "   cat /output/probe.txt"
echo ""
echo " Output directory on host: $OUTPUT_DIR"
echo ""
echo " Verify from host:"
echo "   bash courses/course-64-io-uring-performance/challenges/01-sqe-cqe-inspection/verify.sh"
echo "========================================================"
