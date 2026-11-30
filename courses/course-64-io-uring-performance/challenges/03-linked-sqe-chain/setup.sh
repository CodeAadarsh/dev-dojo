#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/03-linked-sqe-chain"

echo "=== Challenge 03: Linked SQE Chain ==="
echo ""

mkdir -p "$WORK_DIR"

# Create input file
cat > "$WORK_DIR/input.txt" << 'TESTEOF'
linked sqe chain challenge
read this file and write it to output.txt
using IOSQE_IO_LINK in a single io_uring_submit call
the kernel executes read then write sequentially
without any userspace intervention between them
TESTEOF

# Create main.c scaffold
cat > "$WORK_DIR/main.c" << 'CEOF'
/*
 * Challenge 03: Linked SQE Chain
 *
 * Goal: read input.txt into a buffer, then write that buffer to output.txt,
 * using IOSQE_IO_LINK so both ops execute in one io_uring_submit() call.
 *
 * Fill in the TODO sections.
 * Compile: make
 * Run: ./solution
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <liburing.h>
#include <errno.h>

#define BUF_SIZE    65536
#define QUEUE_DEPTH 8
#define INPUT_FILE  "input.txt"
#define OUTPUT_FILE "output.txt"

int main(void) {
    char buf[BUF_SIZE];
    memset(buf, 0, sizeof(buf));

    struct io_uring ring;
    if (io_uring_queue_init(QUEUE_DEPTH, &ring, 0) < 0) {
        perror("io_uring_queue_init");
        return 1;
    }

    int in_fd  = open(INPUT_FILE,  O_RDONLY);
    int out_fd = open(OUTPUT_FILE, O_WRONLY | O_CREAT | O_TRUNC, 0644);
    if (in_fd < 0 || out_fd < 0) { perror("open"); return 1; }

    /*
     * TODO 1: prepare SQE #1 — READ from in_fd into buf, SET IOSQE_IO_LINK
     *
     * struct io_uring_sqe *sqe1 = io_uring_get_sqe(&ring);
     * io_uring_prep_read(sqe1, in_fd, buf, BUF_SIZE, 0);
     * io_uring_sqe_set_flags(sqe1, IOSQE_IO_LINK);
     * io_uring_sqe_set_data64(sqe1, 1);   // tag this SQE as request 1
     */

    /*
     * TODO 2: prepare SQE #2 — WRITE buf to out_fd, NO flags (end of chain)
     *
     * Note: buf contains data from TODO 1's read, but len is not known yet
     * at preparation time. Use BUF_SIZE as the write length — the write CQE
     * will reflect actual bytes written, which may be less than BUF_SIZE.
     * Alternatively, do two io_uring_submit calls (submit read, wait, then
     * submit write with actual byte count). For the linked approach, use BUF_SIZE.
     *
     * struct io_uring_sqe *sqe2 = io_uring_get_sqe(&ring);
     * io_uring_prep_write(sqe2, out_fd, buf, BUF_SIZE, 0);
     * io_uring_sqe_set_data64(sqe2, 2);
     */

    /*
     * TODO 3: submit BOTH SQEs with one call
     * io_uring_submit(&ring);
     */

    /*
     * TODO 4: wait for BOTH CQEs (call io_uring_wait_cqe twice)
     *
     * struct io_uring_cqe *cqe;
     * int read_res = 0, write_res = 0;
     *
     * for (int i = 0; i < 2; i++) {
     *     io_uring_wait_cqe(&ring, &cqe);
     *     if (io_uring_cqe_get_data64(cqe) == 1)
     *         read_res = cqe->res;
     *     else
     *         write_res = cqe->res;
     *     io_uring_cqe_seen(&ring, cqe);
     * }
     *
     * if (read_res < 0 || write_res < 0) {
     *     fprintf(stderr, "chain error: read=%d write=%d\n", read_res, write_res);
     *     return 1;
     * }
     * printf("CHAIN_OK: read=%d write=%d\n", read_res, write_res);
     */

    close(in_fd);
    close(out_fd);
    io_uring_queue_exit(&ring);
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
	rm -f solution output.txt
MEOF

echo "Setup complete."
echo ""
echo "========================================================"
echo " Challenge 03: Linked SQE Chain"
echo "========================================================"
echo ""
echo " Working directory: $WORK_DIR"
echo ""
echo " Steps:"
echo "   cd $WORK_DIR"
echo "   # Edit main.c — fill in TODO 1, 2, 3, 4"
echo "   make"
echo "   ./solution"
echo "   # Expected: CHAIN_OK: read=<N> write=<N>"
echo "   cat output.txt   # should match input.txt"
echo ""
echo " Verify:"
echo "   bash courses/course-64-io-uring-performance/challenges/03-linked-sqe-chain/verify.sh"
echo "========================================================"
