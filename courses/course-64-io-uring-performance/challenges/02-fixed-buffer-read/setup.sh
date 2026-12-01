#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/02-fixed-buffer-read"

echo "=== Challenge 02: Fixed Buffer Read ==="
echo ""

mkdir -p "$WORK_DIR"

# Create test file
cat > "$WORK_DIR/test.txt" << 'TESTEOF'
io_uring fixed buffer read challenge
this content is read with IORING_OP_READ_FIXED
kernel pins pages at registration not per-call
TESTEOF

# Create main.c scaffold
cat > "$WORK_DIR/main.c" << 'CEOF'
/*
 * Challenge 02: Fixed Buffer Read
 * Fill in all TODO sections. Do not change function signatures.
 * Compile: make
 * Run:     ./solution test.txt
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <liburing.h>

#define BUF_SIZE  65536   /* 64 KB */
#define QUEUE_DEPTH 8

int main(int argc, char *argv[]) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <file>\n", argv[0]);
        return 1;
    }

    struct io_uring ring;

    /* TODO 1: initialise io_uring with QUEUE_DEPTH entries, flags=0
     * Use: io_uring_queue_init(QUEUE_DEPTH, &ring, 0)
     * Check return value < 0 and print error with perror("io_uring_queue_init")
     */

    /* TODO 2: allocate a page-aligned buffer of BUF_SIZE bytes and register it
     *
     * Step A: allocate with posix_memalign(&buf, 4096, BUF_SIZE)
     *         buf should be declared as: void *buf = NULL;
     *
     * Step B: build an iovec:
     *         struct iovec iov = { .iov_base = buf, .iov_len = BUF_SIZE };
     *
     * Step C: register:
     *         io_uring_register_buffers(&ring, &iov, 1)
     *         Check return value < 0 and print error with perror("register_buffers")
     */

    /* TODO 3: open argv[1] and submit a READ_FIXED SQE
     *
     * Step A: int fd = open(argv[1], O_RDONLY);
     *         check fd < 0
     *
     * Step B: get SQE:
     *         struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
     *
     * Step C: prep fixed read:
     *         io_uring_prep_read_fixed(sqe, fd, buf, BUF_SIZE, 0, 0)
     *         (last argument 0 = buf_index into registered buffer table)
     *
     * Step D: submit:
     *         io_uring_submit(&ring)
     */

    /* TODO 4: wait for the CQE and print results
     *
     * Step A: struct io_uring_cqe *cqe;
     *         io_uring_wait_cqe(&ring, &cqe)
     *
     * Step B: int bytes_read = cqe->res;
     *         check bytes_read < 0 (it's -errno on error)
     *
     * Step C: print:  printf("READ_FIXED: %d bytes\n", bytes_read);
     *
     * Step D: null-terminate and print file contents:
     *         ((char *)buf)[bytes_read] = '\0';
     *         printf("%s", (char *)buf);
     *
     * Step E: io_uring_cqe_seen(&ring, cqe);
     */

    /* Cleanup */
    close(fd);                     /* NOTE: fd must be declared in TODO 3 */
    io_uring_unregister_buffers(&ring);
    io_uring_queue_exit(&ring);
    free(buf);                     /* NOTE: buf must be declared in TODO 2 */
    return 0;
}
CEOF

# Create Makefile
cat > "$WORK_DIR/Makefile" << 'MEOF'
CC      = gcc
CFLAGS  = -O2 -Wall -Wextra
LDFLAGS = -luring

solution: main.c
	$(CC) $(CFLAGS) -o solution main.c $(LDFLAGS)

clean:
	rm -f solution
MEOF

echo "Setup complete."
echo ""
echo "========================================================"
echo " Challenge 02: Fixed Buffer Read"
echo "========================================================"
echo ""
echo " Working directory: $WORK_DIR"
echo ""
echo " Steps:"
echo "   cd $WORK_DIR"
echo "   # Edit main.c — fill in the four TODO sections"
echo "   make"
echo "   ./solution test.txt"
echo ""
echo " Expected output:"
echo "   READ_FIXED: <N> bytes"
echo "   <contents of test.txt>"
echo ""
echo " Verify:"
echo "   bash courses/course-64-io-uring-performance/challenges/02-fixed-buffer-read/verify.sh"
echo "========================================================"
