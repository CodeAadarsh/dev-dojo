#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/05-multishot-accept"

echo "=== Challenge 05: Multishot Accept ==="
echo ""

mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/main.c" << 'CEOF'
/*
 * Challenge 05: Multishot Accept
 *
 * Implement an HTTP server using multishot accept.
 * The server listens on port 9080, serves 5 connections, and exits.
 *
 * Fill in the TODO sections.
 * Compile: make
 * Run: ./server
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <netinet/in.h>
#include <arpa/inet.h>
#include <sys/socket.h>
#include <liburing.h>
#include <errno.h>

#define PORT        9080
#define QUEUE_DEPTH 64
#define BUF_SIZE    4096
#define MAX_CONNS   5

static const char HTTP_200[] =
    "HTTP/1.1 200 OK\r\n"
    "Content-Type: text/plain\r\n"
    "Content-Length: 2\r\n"
    "Connection: close\r\n"
    "\r\n"
    "OK";

typedef enum {
    REQ_ACCEPT = 1,
    REQ_RECV   = 2,
    REQ_SEND   = 3,
} req_type_t;

struct conn_req {
    req_type_t type;
    int        fd;
    char       buf[BUF_SIZE];
};

static int create_listen_socket(int port) {
    int fd = socket(AF_INET, SOCK_STREAM, 0);
    int opt = 1;
    setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
    setsockopt(fd, SOL_SOCKET, SO_REUSEPORT, &opt, sizeof(opt));
    struct sockaddr_in addr = {
        .sin_family      = AF_INET,
        .sin_port        = htons(port),
        .sin_addr.s_addr = INADDR_ANY,
    };
    bind(fd, (struct sockaddr *)&addr, sizeof(addr));
    listen(fd, 128);
    return fd;
}

/*
 * TODO A: implement submit_multishot_accept
 *
 * static void submit_multishot_accept(struct io_uring *ring,
 *                                     int listen_fd,
 *                                     struct conn_req *req) {
 *     req->type = REQ_ACCEPT;
 *     req->fd   = listen_fd;
 *     struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
 *
 *     // Use io_uring_prep_multishot_accept:
 *     // io_uring_prep_multishot_accept(sqe, listen_fd, NULL, NULL, 0);
 *     // NULL, NULL: we do not need client address here
 *
 *     io_uring_sqe_set_data(sqe, req);
 *     io_uring_submit(ring);
 * }
 */

/*
 * TODO B: implement submit_recv
 *
 * static void submit_recv(struct io_uring *ring, int client_fd) {
 *     struct conn_req *req = calloc(1, sizeof(*req));
 *     req->type = REQ_RECV;
 *     req->fd   = client_fd;
 *     struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
 *     io_uring_prep_recv(sqe, client_fd, req->buf, BUF_SIZE, 0);
 *     io_uring_sqe_set_data(sqe, req);
 *     io_uring_submit(ring);
 * }
 */

/*
 * TODO C: implement submit_send
 *
 * static void submit_send(struct io_uring *ring, int client_fd) {
 *     struct conn_req *req = calloc(1, sizeof(*req));
 *     req->type = REQ_SEND;
 *     req->fd   = client_fd;
 *     struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
 *     io_uring_prep_send(sqe, client_fd, HTTP_200, sizeof(HTTP_200) - 1, 0);
 *     io_uring_sqe_set_data(sqe, req);
 *     io_uring_submit(ring);
 * }
 */

int main(void) {
    struct io_uring ring;
    if (io_uring_queue_init(QUEUE_DEPTH, &ring, 0) < 0) {
        perror("io_uring_queue_init");
        return 1;
    }

    int listen_fd = create_listen_socket(PORT);
    printf("Listening on port %d\n", PORT);

    struct conn_req *accept_req = calloc(1, sizeof(*accept_req));

    /*
     * TODO D: call submit_multishot_accept to arm the accept SQE
     * submit_multishot_accept(&ring, listen_fd, accept_req);
     */

    int served = 0;
    struct io_uring_cqe *cqe;

    while (served < MAX_CONNS) {
        io_uring_wait_cqe(&ring, &cqe);
        struct conn_req *req = io_uring_cqe_get_data(cqe);

        if (!req) {
            io_uring_cqe_seen(&ring, cqe);
            continue;
        }

        /*
         * TODO E: handle each CQE type
         *
         * switch (req->type) {
         * case REQ_ACCEPT:
         *     if (cqe->res >= 0) {
         *         // cqe->res is the new client fd
         *         submit_recv(&ring, cqe->res);
         *     }
         *     // If IORING_CQE_F_MORE is NOT set, multishot ended — re-arm
         *     if (!(cqe->flags & IORING_CQE_F_MORE)) {
         *         submit_multishot_accept(&ring, listen_fd, accept_req);
         *     }
         *     break;
         *
         * case REQ_RECV:
         *     if (cqe->res > 0) {
         *         submit_send(&ring, req->fd);
         *     } else {
         *         close(req->fd);
         *     }
         *     free(req);
         *     break;
         *
         * case REQ_SEND:
         *     close(req->fd);
         *     free(req);
         *     served++;
         *     printf("served %d/%d\n", served, MAX_CONNS);
         *     break;
         * }
         */

        io_uring_cqe_seen(&ring, cqe);
    }

    printf("MULTISHOT_OK: served=%d\n", served);
    close(listen_fd);
    io_uring_queue_exit(&ring);
    free(accept_req);
    return 0;
}
CEOF

cat > "$WORK_DIR/Makefile" << 'MEOF'
CC      = gcc
CFLAGS  = -O2 -Wall -Wextra
LDFLAGS = -luring

server: main.c
	$(CC) $(CFLAGS) -o server main.c $(LDFLAGS)

clean:
	rm -f server
MEOF

echo "Setup complete."
echo ""
echo "========================================================"
echo " Challenge 05: Multishot Accept"
echo "========================================================"
echo ""
echo " Working directory: $WORK_DIR"
echo ""
echo " Steps:"
echo "   cd $WORK_DIR"
echo "   # Edit main.c — fill in TODO A, B, C, D, E"
echo "   make"
echo "   ./server &"
echo "   curl -s http://localhost:9080/   # repeat 5 times"
echo ""
echo " Verify:"
echo "   bash courses/course-64-io-uring-performance/challenges/05-multishot-accept/verify.sh"
echo "========================================================"
