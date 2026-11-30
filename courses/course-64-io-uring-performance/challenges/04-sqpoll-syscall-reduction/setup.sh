#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-uring-sqpoll"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/04-sqpoll-syscall-reduction"

echo "=== Challenge 04: SQPOLL Syscall Reduction ==="
echo ""

docker rm -f "$CONTAINER" 2>/dev/null || true
mkdir -p "$WORK_DIR"

echo "[1/4] Launching privileged container $CONTAINER..."
docker run -d \
  --privileged \
  --name "$CONTAINER" \
  -v "$WORK_DIR":/output \
  ubuntu:22.04 \
  sleep infinity

echo "[2/4] Installing tools..."
docker exec "$CONTAINER" bash -c "
  apt-get update -qq 2>/dev/null
  apt-get install -y -qq gcc make liburing-dev strace 2>/dev/null
  echo 'done'
"

echo "[3/4] Creating scaffold..."
docker exec "$CONTAINER" bash -c "mkdir -p /workspace"

docker exec "$CONTAINER" bash -c "cat > /workspace/test_file.txt << 'TF'
sqpoll kernel thread polling test
this file is read 100 times via IORING_SETUP_SQPOLL
no io_uring_enter for submission
TF"

docker exec "$CONTAINER" bash -c "cat > /workspace/main.c << 'CEOF'
/*
 * Challenge 04: SQPOLL Syscall Reduction
 *
 * Implement a reader that opens io_uring with IORING_SETUP_SQPOLL
 * and reads test_file.txt 100 times. The key: no io_uring_enter for
 * submission — the kernel sq_thread polls the SQ ring.
 *
 * Fill in the TODO sections.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <liburing.h>
#include <time.h>

#define BUF_SIZE    4096
#define QUEUE_DEPTH 32
#define ITERATIONS  100

int main(void) {
    char buf[BUF_SIZE];
    struct io_uring ring;
    struct io_uring_params params;

    /*
     * TODO 1: initialise io_uring with SQPOLL
     *
     * memset(&params, 0, sizeof(params));
     * params.flags = IORING_SETUP_SQPOLL;
     * params.sq_thread_idle = 10000;  // 10 seconds idle before sq_thread sleeps
     *
     * int ret = io_uring_queue_init_params(QUEUE_DEPTH, &ring, &params);
     * if (ret < 0) {
     *     perror("io_uring_queue_init_params");
     *     // Note: SQPOLL requires CAP_SYS_NICE (available in privileged container)
     *     return 1;
     * }
     */

    int fd = open("/workspace/test_file.txt", O_RDONLY);
    if (fd < 0) { perror("open"); return 1; }

    int completed = 0;

    /*
     * TODO 2: loop ITERATIONS times, submitting a READ SQE each iteration
     *
     * for (int i = 0; i < ITERATIONS; i++) {
     *     struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
     *     if (!sqe) {
     *         // Ring full — wait for a completion first
     *         struct io_uring_cqe *cqe;
     *         io_uring_wait_cqe(&ring, &cqe);
     *         io_uring_cqe_seen(&ring, cqe);
     *         completed++;
     *         sqe = io_uring_get_sqe(&ring);
     *     }
     *     io_uring_prep_read(sqe, fd, buf, BUF_SIZE, 0);
     *     io_uring_sqe_set_data64(sqe, i);
     *
     *     // With SQPOLL: io_uring_submit advances sq_tail but does NOT
     *     // call io_uring_enter for submission.
     *     // The kernel sq_thread picks it up autonomously.
     *     io_uring_submit(&ring);
     * }
     */

    /*
     * TODO 3: drain remaining CQEs
     *
     * while (completed < ITERATIONS) {
     *     struct io_uring_cqe *cqe;
     *     io_uring_wait_cqe(&ring, &cqe);
     *     if (cqe->res < 0) {
     *         fprintf(stderr, "read error: %d\n", cqe->res);
     *     }
     *     io_uring_cqe_seen(&ring, cqe);
     *     completed++;
     * }
     * printf("SQPOLL_OK: reads=%d\n", completed);
     */

    close(fd);
    io_uring_queue_exit(&ring);
    return 0;
}
CEOF"

docker exec "$CONTAINER" bash -c "cat > /workspace/Makefile << 'MEOF'
CC      = gcc
CFLAGS  = -O2 -Wall -Wextra
LDFLAGS = -luring

sqpoll_reader: main.c
	\$(CC) \$(CFLAGS) -o sqpoll_reader main.c \$(LDFLAGS)

clean:
	rm -f sqpoll_reader
MEOF"

echo "[4/4] Setup complete."
echo ""
echo "========================================================"
echo " Challenge 04: SQPOLL Syscall Reduction"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it $CONTAINER bash"
echo ""
echo " Inside the container:"
echo "   cd /workspace"
echo "   # Edit main.c — fill in TODO 1, 2, 3"
echo "   make"
echo "   # Run under strace and save summary:"
echo "   strace -c ./sqpoll_reader 2> /output/strace.txt"
echo "   cat /output/strace.txt"
echo ""
echo " Host output dir: $WORK_DIR"
echo ""
echo " Verify from host:"
echo "   bash courses/course-64-io-uring-performance/challenges/04-sqpoll-syscall-reduction/verify.sh"
echo "========================================================"
