#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-uring-zc"
WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/08-zerocopy-send"

echo "=== Challenge 08: Zero-Copy Send ==="
echo ""

docker rm -f "$CONTAINER" 2>/dev/null || true
mkdir -p "$WORK_DIR"

# Use Ubuntu 24.04 for kernel 6.8 (SEND_ZC requires 6.0+)
echo "[1/4] Launching privileged Ubuntu 24.04 container (kernel 6.8)..."
docker run -d \
  --privileged \
  --name "$CONTAINER" \
  -v "$WORK_DIR":/output \
  ubuntu:24.04 \
  sleep infinity

echo "[2/4] Installing build tools..."
docker exec "$CONTAINER" bash -c "
  apt-get update -qq 2>/dev/null
  apt-get install -y -qq gcc make liburing-dev 2>/dev/null
  echo 'done'
"

echo "[3/4] Creating scaffold..."
docker exec "$CONTAINER" bash -c "mkdir -p /workspace"

# Write C source locally then copy into container to avoid bash -n heredoc-in-string issues
_TMP=$(mktemp)
cat > "$_TMP" << 'CEOF'
/*
 * Challenge 08: Zero-Copy Send (IORING_OP_SEND_ZC)
 *
 * This program:
 * 1. Creates a loopback TCP server on 127.0.0.1:9999
 * 2. Connects a client socket to it
 * 3. Uses IORING_OP_SEND_ZC to send 1MB from client to server
 * 4. Waits for both CQEs: the send CQE and the notification CQE
 * 5. Prints ZC_OK: sent=<N>
 *
 * Fill in the TODO sections.
 * Requires kernel >= 6.0 for IORING_OP_SEND_ZC.
 *
 * Compile: make
 * Run: ./zc_send
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <liburing.h>

#define PORT      9999
#define BUF_SIZE  (1 * 1024 * 1024)   /* 1 MB */
#define QUEUE_DEPTH 16

#define REQ_SEND 1

static int create_server(void) {
    int sfd = socket(AF_INET, SOCK_STREAM, 0);
    int opt = 1;
    setsockopt(sfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
    struct sockaddr_in addr = {
        .sin_family = AF_INET,
        .sin_port   = htons(PORT),
        .sin_addr.s_addr = inet_addr("127.0.0.1"),
    };
    bind(sfd, (struct sockaddr *)&addr, sizeof(addr));
    listen(sfd, 5);
    return sfd;
}

static int create_client(void) {
    int cfd = socket(AF_INET, SOCK_STREAM, 0);
    struct sockaddr_in addr = {
        .sin_family = AF_INET,
        .sin_port   = htons(PORT),
        .sin_addr.s_addr = inet_addr("127.0.0.1"),
    };
    connect(cfd, (struct sockaddr *)&addr, sizeof(addr));
    return cfd;
}

int main(void) {
    /* Check kernel supports SEND_ZC */
    struct io_uring probe_ring;
    io_uring_queue_init(1, &probe_ring, 0);
    struct io_uring_probe *probe = io_uring_get_probe_ring(&probe_ring);
    if (!probe || !io_uring_opcode_supported(probe, IORING_OP_SEND_ZC)) {
        printf("SKIP: IORING_OP_SEND_ZC not supported on this kernel\n");
        if (probe) io_uring_free_probe(probe);
        io_uring_queue_exit(&probe_ring);
        return 0;
    }
    io_uring_free_probe(probe);
    io_uring_queue_exit(&probe_ring);

    /* Set up loopback TCP */
    int server_fd = create_server();
    int client_fd = create_client();
    int conn_fd   = accept(server_fd, NULL, NULL);  /* blocking accept is fine here */

    /* Allocate send buffer */
    char *send_buf = malloc(BUF_SIZE);
    if (!send_buf) { perror("malloc"); return 1; }
    memset(send_buf, 0x42, BUF_SIZE);  /* fill with 'B' */

    struct io_uring ring;

    /*
     * TODO 1: initialise io_uring with QUEUE_DEPTH entries
     * io_uring_queue_init(QUEUE_DEPTH, &ring, 0);
     */

    /*
     * TODO 2: submit IORING_OP_SEND_ZC SQE
     *
     * struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
     *
     * Use io_uring_prep_send_zc:
     *   io_uring_prep_send_zc(sqe, client_fd, send_buf, BUF_SIZE, 0, 0);
     *   The last argument (zc_flags) is 0 for the basic case.
     *   (Use IORING_RECVSEND_FIXED_BUF if using registered buffers — not required here)
     *
     * Tag with REQ_SEND:
     *   io_uring_sqe_set_data64(sqe, REQ_SEND);
     *
     * io_uring_submit(&ring);
     */

    /*
     * TODO 3: wait for TWO CQEs
     *
     * CQE #1: the send itself
     *   - cqe->res >= 0: bytes sent
     *   - cqe->flags & IORING_CQE_F_MORE: set while notification is pending
     *
     * CQE #2: the notification
     *   - cqe->flags & IORING_CQE_F_NOTIF: set
     *   - cqe->res == 0
     *   - After this CQE, send_buf is safe to free
     *
     * int bytes_sent = 0;
     * int got_notif  = 0;
     * int cqe_count  = 0;
     *
     * while (!got_notif) {
     *     struct io_uring_cqe *cqe;
     *     io_uring_wait_cqe(&ring, &cqe);
     *     cqe_count++;
     *
     *     if (cqe->flags & IORING_CQE_F_NOTIF) {
     *         got_notif = 1;
     *     } else if (io_uring_cqe_get_data64(cqe) == REQ_SEND) {
     *         if (cqe->res < 0) {
     *             fprintf(stderr, "SEND_ZC error: %d (%s)\n", -cqe->res, strerror(-cqe->res));
     *             io_uring_cqe_seen(&ring, cqe);
     *             return 1;
     *         }
     *         bytes_sent = cqe->res;
     *     }
     *
     *     io_uring_cqe_seen(&ring, cqe);
     * }
     *
     * printf("ZC_OK: sent=%d cqes=%d\n", bytes_sent, cqe_count);
     */

    free(send_buf);
    close(conn_fd);
    close(client_fd);
    close(server_fd);
    io_uring_queue_exit(&ring);
    return 0;
}
CEOF
docker cp "$_TMP" "$CONTAINER":/workspace/main.c
rm -f "$_TMP"

_TMP2=$(mktemp)
cat > "$_TMP2" << 'MEOF'
CC      = gcc
CFLAGS  = -O2 -Wall -Wextra
LDFLAGS = -luring

zc_send: main.c
	\$(CC) \$(CFLAGS) -o zc_send main.c \$(LDFLAGS)

clean:
	rm -f zc_send
MEOF
docker cp "$_TMP2" "$CONTAINER":/workspace/Makefile
rm -f "$_TMP2"

echo "[4/4] Setup complete."
echo ""
echo "========================================================"
echo " Challenge 08: Zero-Copy Send"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it $CONTAINER bash"
echo ""
echo " Inside the container:"
echo "   cd /workspace"
echo "   # Edit main.c — fill in TODO 1, 2, 3"
echo "   make"
echo "   ./zc_send"
echo "   # Expected: ZC_OK: sent=1048576 cqes=2"
echo ""
echo " Host output dir: $WORK_DIR"
echo ""
echo " Verify from host:"
echo "   bash courses/course-64-io-uring-performance/challenges/08-zerocopy-send/verify.sh"
echo "========================================================"
