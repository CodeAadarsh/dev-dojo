# Solution — Multishot Accept

## Completed implementation

```c
static void submit_multishot_accept(struct io_uring *ring,
                                    int listen_fd,
                                    struct conn_req *req) {
    req->type = REQ_ACCEPT;
    req->fd   = listen_fd;
    struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
    io_uring_prep_multishot_accept(sqe, listen_fd, NULL, NULL, 0);
    io_uring_sqe_set_data(sqe, req);
    io_uring_submit(ring);
}

static void submit_recv(struct io_uring *ring, int client_fd) {
    struct conn_req *req = calloc(1, sizeof(*req));
    req->type = REQ_RECV;
    req->fd   = client_fd;
    struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
    io_uring_prep_recv(sqe, client_fd, req->buf, BUF_SIZE, 0);
    io_uring_sqe_set_data(sqe, req);
    io_uring_submit(ring);
}

static void submit_send(struct io_uring *ring, int client_fd) {
    struct conn_req *req = calloc(1, sizeof(*req));
    req->type = REQ_SEND;
    req->fd   = client_fd;
    struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
    io_uring_prep_send(sqe, client_fd, HTTP_200, sizeof(HTTP_200) - 1, 0);
    io_uring_sqe_set_data(sqe, req);
    io_uring_submit(ring);
}
```

Main loop (TODO D and TODO E):

```c
// TODO D
submit_multishot_accept(&ring, listen_fd, accept_req);

// TODO E
switch (req->type) {
case REQ_ACCEPT:
    if (cqe->res >= 0) {
        submit_recv(&ring, cqe->res);
    }
    if (!(cqe->flags & IORING_CQE_F_MORE)) {
        submit_multishot_accept(&ring, listen_fd, accept_req);
    }
    break;

case REQ_RECV:
    if (cqe->res > 0) {
        submit_send(&ring, req->fd);
    } else {
        close(req->fd);
    }
    free(req);
    break;

case REQ_SEND:
    close(req->fd);
    free(req);
    served++;
    printf("served %d/%d\n", served, MAX_CONNS);
    break;
}
```

## Key points

- `io_uring_prep_multishot_accept` sets `sqe->ioprio |= IORING_ACCEPT_MULTISHOT` internally
- Each accepted connection posts a CQE with `IORING_CQE_F_MORE` set if the SQE is still armed
- The accept SQE is **not** consumed until an error or explicit cancellation
- If `IORING_CQE_F_MORE` is absent, the kernel cancelled the multishot (e.g., `listen_fd` closed)

## Kernel requirement

Multishot accept requires kernel 5.19+. On Ubuntu 22.04 HWE (5.15.x), this may not be available. If `io_uring_prep_multishot_accept` fails with `EINVAL` (from the CQE's res), fall back to single-shot accept or run on a 5.19+ kernel.

## Flag

`KUBE{multishot_accept_one_sqe_many_conns}`
