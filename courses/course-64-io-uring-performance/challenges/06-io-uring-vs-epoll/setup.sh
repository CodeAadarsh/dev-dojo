#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/06-io-uring-vs-epoll"

echo "=== Challenge 06: io_uring vs epoll Benchmark ==="
echo ""

mkdir -p "$WORK_DIR"

# ── epoll server ──────────────────────────────────────────────────────────────
cat > "$WORK_DIR/epoll_server.c" << 'CEOF'
/*
 * epoll_server.c — edge-triggered epoll HTTP echo server
 * Listens on port 9081, responds HTTP 200 "OK" to every request.
 * Full implementation provided — no TODOs.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <fcntl.h>
#include <errno.h>
#include <netinet/in.h>
#include <sys/epoll.h>
#include <sys/socket.h>

#define PORT      9081
#define MAX_EVENTS 128
#define BUF_SIZE   4096

static const char HTTP_200[] =
    "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK";

static void set_nonblocking(int fd) {
    int flags = fcntl(fd, F_GETFL, 0);
    fcntl(fd, F_SETFL, flags | O_NONBLOCK);
}

int main(void) {
    int epfd = epoll_create1(0);
    int listen_fd = socket(AF_INET, SOCK_STREAM | SOCK_NONBLOCK, 0);
    int opt = 1;
    setsockopt(listen_fd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
    setsockopt(listen_fd, SOL_SOCKET, SO_REUSEPORT, &opt, sizeof(opt));
    struct sockaddr_in addr = {
        .sin_family = AF_INET, .sin_port = htons(PORT), .sin_addr.s_addr = INADDR_ANY
    };
    bind(listen_fd, (struct sockaddr *)&addr, sizeof(addr));
    listen(listen_fd, 1024);

    struct epoll_event ev = { .events = EPOLLIN | EPOLLET, .data.fd = listen_fd };
    epoll_ctl(epfd, EPOLL_CTL_ADD, listen_fd, &ev);
    printf("epoll server listening on :%d\n", PORT);

    struct epoll_event events[MAX_EVENTS];
    char buf[BUF_SIZE];

    while (1) {
        int n = epoll_wait(epfd, events, MAX_EVENTS, -1);
        for (int i = 0; i < n; i++) {
            int fd = events[i].data.fd;
            if (fd == listen_fd) {
                while (1) {
                    int cfd = accept4(listen_fd, NULL, NULL, SOCK_NONBLOCK);
                    if (cfd < 0) break;
                    struct epoll_event cev = { .events = EPOLLIN | EPOLLET, .data.fd = cfd };
                    epoll_ctl(epfd, EPOLL_CTL_ADD, cfd, &cev);
                }
            } else {
                int r = read(fd, buf, BUF_SIZE);
                if (r > 0) {
                    write(fd, HTTP_200, sizeof(HTTP_200) - 1);
                }
                close(fd);
                epoll_ctl(epfd, EPOLL_CTL_DEL, fd, NULL);
            }
        }
    }
}
CEOF

# ── io_uring server ──────────────────────────────────────────────────────────
cat > "$WORK_DIR/uring_server.c" << 'CEOF'
/*
 * uring_server.c — io_uring HTTP server
 * Listens on port 9082, responds HTTP 200 "OK" to every request.
 * Uses single-shot accept (compatible with kernels < 5.19).
 * Full implementation provided — no TODOs.
 */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <netinet/in.h>
#include <sys/socket.h>
#include <liburing.h>

#define PORT        9082
#define QUEUE_DEPTH 256
#define BUF_SIZE    4096

static const char HTTP_200[] =
    "HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK";

typedef enum { REQ_ACCEPT = 1, REQ_RECV, REQ_SEND } req_t;

struct conn {
    req_t type;
    int   fd;
    char  buf[BUF_SIZE];
};

static void arm_accept(struct io_uring *ring, int lfd, struct conn *c) {
    c->type = REQ_ACCEPT; c->fd = lfd;
    struct io_uring_sqe *s = io_uring_get_sqe(ring);
    io_uring_prep_accept(s, lfd, NULL, NULL, 0);
    io_uring_sqe_set_data(s, c);
    io_uring_submit(ring);
}

static void arm_recv(struct io_uring *ring, int cfd) {
    struct conn *c = calloc(1, sizeof(*c));
    c->type = REQ_RECV; c->fd = cfd;
    struct io_uring_sqe *s = io_uring_get_sqe(ring);
    io_uring_prep_recv(s, cfd, c->buf, BUF_SIZE, 0);
    io_uring_sqe_set_data(s, c);
    io_uring_submit(ring);
}

static void arm_send(struct io_uring *ring, int cfd) {
    struct conn *c = calloc(1, sizeof(*c));
    c->type = REQ_SEND; c->fd = cfd;
    struct io_uring_sqe *s = io_uring_get_sqe(ring);
    io_uring_prep_send(s, cfd, HTTP_200, sizeof(HTTP_200) - 1, 0);
    io_uring_sqe_set_data(s, c);
    io_uring_submit(ring);
}

int main(void) {
    struct io_uring ring;
    io_uring_queue_init(QUEUE_DEPTH, &ring, 0);

    int lfd = socket(AF_INET, SOCK_STREAM, 0);
    int opt = 1;
    setsockopt(lfd, SOL_SOCKET, SO_REUSEADDR, &opt, sizeof(opt));
    setsockopt(lfd, SOL_SOCKET, SO_REUSEPORT, &opt, sizeof(opt));
    struct sockaddr_in addr = {
        .sin_family = AF_INET, .sin_port = htons(PORT), .sin_addr.s_addr = INADDR_ANY
    };
    bind(lfd, (struct sockaddr *)&addr, sizeof(addr));
    listen(lfd, 1024);
    printf("io_uring server listening on :%d\n", PORT);

    struct conn *accept_conn = calloc(1, sizeof(*accept_conn));
    arm_accept(&ring, lfd, accept_conn);

    struct io_uring_cqe *cqe;
    while (1) {
        io_uring_wait_cqe(&ring, &cqe);
        struct conn *c = io_uring_cqe_get_data(cqe);
        if (!c) { io_uring_cqe_seen(&ring, cqe); continue; }

        switch (c->type) {
        case REQ_ACCEPT:
            if (cqe->res >= 0) arm_recv(&ring, cqe->res);
            arm_accept(&ring, lfd, c);
            break;
        case REQ_RECV:
            if (cqe->res > 0) arm_send(&ring, c->fd);
            else { close(c->fd); free(c); }
            break;
        case REQ_SEND:
            close(c->fd);
            free(c);
            break;
        }
        io_uring_cqe_seen(&ring, cqe);
    }
}
CEOF

cat > "$WORK_DIR/Makefile" << 'MEOF'
CC      = gcc
CFLAGS  = -O2 -Wall
LDFLAGS = -luring

all: epoll_server uring_server

epoll_server: epoll_server.c
	$(CC) $(CFLAGS) -o epoll_server epoll_server.c

uring_server: uring_server.c
	$(CC) $(CFLAGS) -o uring_server uring_server.c $(LDFLAGS)

clean:
	rm -f epoll_server uring_server
MEOF

echo "Setup complete."
echo ""
echo "========================================================"
echo " Challenge 06: io_uring vs epoll Benchmark"
echo "========================================================"
echo ""
echo " Working directory: $WORK_DIR"
echo ""
echo " Install wrk if needed:"
echo "   brew install wrk          # macOS"
echo "   apt-get install wrk       # Ubuntu"
echo ""
echo " Steps:"
echo "   cd $WORK_DIR"
echo "   make"
echo "   # Run the benchmark script from brief.md"
echo "   # Then: cat result.json"
echo ""
echo " Verify:"
echo "   bash courses/course-64-io-uring-performance/challenges/06-io-uring-vs-epoll/verify.sh"
echo "========================================================"
