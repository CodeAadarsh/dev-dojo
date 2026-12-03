# io_uring Networking: Accept, Recv, Send, and Zero-Copy

The standard epoll-based TCP server calls `accept()`, `recv()`, and `send()` as separate syscalls. At 100K connections/second, the accept loop alone is 100K syscalls per second. io_uring replaces all three with SQE submissions, and multishot accept eliminates re-arming entirely. This module builds toward a complete io_uring HTTP server.

---

## IORING_OP_ACCEPT

```c
struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);

struct sockaddr_storage client_addr;
socklen_t client_addrlen = sizeof(client_addr);

io_uring_prep_accept(sqe,
    listen_fd,
    (struct sockaddr *)&client_addr,
    &client_addrlen,
    0);           // flags (SOCK_NONBLOCK, SOCK_CLOEXEC)
io_uring_sqe_set_data(sqe, ACCEPT_REQ);
io_uring_submit(&ring);

// CQE: res = new client fd (or -errno on error)
// After processing: must re-submit accept SQE to accept next connection
```

The CQE `res` field contains the new socket fd on success, negative errno on failure. After each accepted connection, you must re-submit the accept SQE — this is called **single-shot** accept.

---

## Multishot Accept (kernel 5.19+)

Multishot accept submits one SQE and the kernel keeps accepting connections, posting one CQE per new connection, until cancelled:

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_multishot_accept(sqe, listen_fd, NULL, NULL, 0);
io_uring_sqe_set_data(sqe, MULTISHOT_ACCEPT_REQ);
io_uring_submit(&ring);

// Now drain CQEs:
struct io_uring_cqe *cqe;
io_uring_wait_cqe(&ring, &cqe);
// cqe->res = new fd
// cqe->flags & IORING_CQE_F_MORE: if set, more CQEs coming (accept still armed)
//                                  if not set, accept has terminated (re-submit needed)
int new_fd = cqe->res;
bool more_coming = cqe->flags & IORING_CQE_F_MORE;
io_uring_cqe_seen(&ring, cqe);
```

If `IORING_CQE_F_MORE` is not set in a CQE, the multishot operation has terminated (e.g., `listen_fd` was closed, or error) and needs re-submission.

The multishot pattern reduces SQE submissions from one per connection to one per server lifetime (or until error).

---

## IORING_OP_RECV

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_recv(sqe, client_fd, buf, BUF_SIZE, 0);
io_uring_sqe_set_data(sqe, (void *)(uintptr_t)client_fd);
io_uring_submit(&ring);

// CQE: res = bytes received, or -ECONNRESET, -EPIPE, etc.
// res == 0: peer closed connection (EOF)
```

For registered files and fixed buffers:

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_recv(sqe, file_index, bufs[buf_idx], BUF_SIZE, 0);
io_uring_sqe_set_flags(sqe, IOSQE_FIXED_FILE);
// If using fixed buffers: use io_uring_prep_read_fixed instead (sockets work too)
```

### Multishot recv (kernel 5.19+)

Similar to multishot accept: one SQE, many CQEs, one per received message:

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_recv_multishot(sqe, client_fd, NULL, 0, 0);
// NULL addr: use provided buffer ring (IOSQE_BUFFER_SELECT)
sqe->buf_group = BUF_GROUP_0;
io_uring_sqe_set_flags(sqe, IOSQE_BUFFER_SELECT);
```

---

## IORING_OP_SEND

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_send(sqe, client_fd, response_buf, response_len, 0);
io_uring_sqe_set_data(sqe, SEND_REQ);
io_uring_submit(&ring);

// CQE: res = bytes sent, or -errno
// res < response_len: short write; must re-submit with offset
```

---

## Building an io_uring HTTP Server

The connection lifecycle maps to SQEs:

```text
  ┌─────────────────────────────────────────────────────────────────────┐
  │                      io_uring event loop                            │
  │                                                                     │
  │  MULTISHOT_ACCEPT_REQ CQE ──► new fd                               │
  │       │                         │                                   │
  │       │                         ▼                                   │
  │       │                  submit RECV SQE (fd, buf)                  │
  │       │                         │                                   │
  │       │                         ▼ CQE arrives                       │
  │       │                  parse HTTP request from buf                │
  │       │                         │                                   │
  │       │                         ▼                                   │
  │       │                  submit SEND SQE (fd, response)             │
  │       │                   IOSQE_IO_LINK                             │
  │       │                         │                                   │
  │       └─────────────────► submit CLOSE SQE (fd)                     │
  │                                                                     │
  └─────────────────────────────────────────────────────────────────────┘
```

Minimal implementation:

```c
#include <liburing.h>
#include <netinet/in.h>

#define PORT      8080
#define QUEUE_DEPTH 256
#define BUF_SIZE  4096

typedef enum { REQ_ACCEPT = 0, REQ_RECV, REQ_SEND } req_type_t;

struct request {
    req_type_t type;
    int fd;
    char buf[BUF_SIZE];
};

static const char *http_200 =
    "HTTP/1.1 200 OK\r\n"
    "Content-Length: 13\r\n"
    "Connection: close\r\n"
    "\r\n"
    "Hello, World!";
static size_t http_200_len;

void submit_accept(struct io_uring *ring, int listen_fd, struct request *req) {
    req->type = REQ_ACCEPT;
    req->fd   = listen_fd;
    struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
    io_uring_prep_multishot_accept(sqe, listen_fd, NULL, NULL, 0);
    io_uring_sqe_set_data(sqe, req);
}

void submit_recv(struct io_uring *ring, int client_fd) {
    struct request *req = calloc(1, sizeof(*req));
    req->type = REQ_RECV;
    req->fd   = client_fd;
    struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
    io_uring_prep_recv(sqe, client_fd, req->buf, BUF_SIZE, 0);
    io_uring_sqe_set_data(sqe, req);
    io_uring_submit(ring);
}

void submit_send(struct io_uring *ring, int client_fd) {
    struct request *req = calloc(1, sizeof(*req));
    req->type = REQ_SEND;
    req->fd   = client_fd;
    struct io_uring_sqe *sqe = io_uring_get_sqe(ring);
    io_uring_prep_send(sqe, client_fd, http_200, http_200_len, 0);
    io_uring_sqe_set_flags(sqe, IOSQE_IO_LINK);
    io_uring_sqe_set_data(sqe, req);
    // Chain close after send
    struct io_uring_sqe *close_sqe = io_uring_get_sqe(ring);
    io_uring_prep_close(close_sqe, client_fd);
    io_uring_sqe_set_data(close_sqe, NULL);
    io_uring_submit(ring);
}

int main(void) {
    http_200_len = strlen(http_200);
    struct io_uring ring;
    io_uring_queue_init(QUEUE_DEPTH, &ring, 0);

    int listen_fd = socket(AF_INET, SOCK_STREAM, 0);
    int one = 1;
    setsockopt(listen_fd, SOL_SOCKET, SO_REUSEPORT, &one, sizeof(one));
    struct sockaddr_in addr = {
        .sin_family = AF_INET,
        .sin_port   = htons(PORT),
        .sin_addr.s_addr = INADDR_ANY,
    };
    bind(listen_fd, (struct sockaddr *)&addr, sizeof(addr));
    listen(listen_fd, 1024);

    struct request *accept_req = calloc(1, sizeof(*accept_req));
    submit_accept(&ring, listen_fd, accept_req);
    io_uring_submit(&ring);

    struct io_uring_cqe *cqe;
    while (1) {
        io_uring_wait_cqe(&ring, &cqe);
        struct request *req = io_uring_cqe_get_data(cqe);

        if (!req) {
            // close completion
            io_uring_cqe_seen(&ring, cqe);
            continue;
        }

        switch (req->type) {
        case REQ_ACCEPT:
            if (cqe->res >= 0) {
                submit_recv(&ring, cqe->res);
            }
            if (!(cqe->flags & IORING_CQE_F_MORE)) {
                // multishot ended; re-arm
                submit_accept(&ring, listen_fd, req);
                io_uring_submit(&ring);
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
            free(req);
            break;
        }
        io_uring_cqe_seen(&ring, cqe);
    }
}
```

---

## IORING_OP_SEND_ZC: Zero-Copy Send (kernel 6.0+)

Normal `send()` copies data from userspace into the kernel socket buffer. Zero-copy send maps the userspace pages directly into the kernel's network stack, eliminating the copy for large sends.

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_send_zc(sqe, fd, buf, len, 0, 0);
// flags: IORING_RECVSEND_FIXED_BUF to use registered buffer
io_uring_sqe_set_data(sqe, REQ_SEND_ZC);
io_uring_submit(&ring);

// Two CQEs are posted for each zero-copy send:
// 1. First CQE: res >= 0 (bytes sent), flags & IORING_CQE_F_MORE set
//    -> data has left the socket layer, still in kernel net stack
// 2. Notification CQE: res == 0, flags & IORING_CQE_F_NOTIF set
//    -> kernel is done with the buffer; you may now reuse/free buf
```

The two-CQE protocol is essential: you must NOT reuse `buf` until you receive the notification CQE. If you free `buf` after the first CQE, the kernel may still be reading from it.

```c
// Handling both CQEs
if (cqe->flags & IORING_CQE_F_MORE) {
    // First CQE: send is in progress, do not reuse buf
} else if (cqe->flags & IORING_CQE_F_NOTIF) {
    // Notification: buf is safe to reuse
    free_buffer(req->buf);
} else {
    // Single CQE (non-zero-copy path, or error)
}
```

### When zero-copy is beneficial

| Payload size | Zero-copy benefit |
|-------------|-------------------|
| < 10KB | Overhead of page mapping > copy cost — use regular send |
| 10KB–100KB | Break-even, benchmark for your workload |
| > 100KB | Significant win; each copy eliminated is 1 memcpy of that size |

Kernel uses a threshold internally: very small sends fall back to copying even with SEND_ZC.

---

## Connection State Machine for a High-Performance Server

```text
State per connection:
  ACCEPTING  → accept SQE armed (multishot, one global)
  READING    → recv SQE armed for this fd
  PROCESSING → application logic, no SQE pending
  WRITING    → send SQE (possibly SEND_ZC) armed
  CLOSING    → close SQE armed (linked after send)

Transition triggers:
  accept CQE (res >= 0)         → allocate conn, arm READING
  recv CQE (res > 0)            → PROCESSING
  recv CQE (res == 0)           → EOF: arm CLOSING
  recv CQE (res < 0)            → error: close directly
  send CQE (first, F_MORE)      → still WRITING (zerocopy in flight)
  send/notify CQE (no F_MORE)   → CLOSING (linked close fires)
```

This state machine fits entirely in a single-threaded event loop. No mutexes, no cross-thread coordination.

---

## Comparison: epoll HTTP Server vs io_uring HTTP Server

```text
               epoll (baseline)       io_uring (multishot + link)
               ───────────────────    ─────────────────────────────
Accept loop    accept() per conn      multishot: one SQE forever
Recv           epoll_wait + recv()    recv SQE, CQE on completion
Parse          userspace              userspace (same)
Send           send() syscall         send SQE linked to close SQE
Close          close() syscall        close SQE (part of link chain)

Syscalls/req   ~4 (wait,acc,recv,snd) ~1 (io_uring_enter for submit+wait)
Syscalls/req   with SQPOLL: 0
```

---

## Debugging io_uring Networking

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `IORING_OP_ACCEPT` CQE returns `-EAGAIN` | listen socket is set `O_NONBLOCK` and no connection arrived yet | Remove `O_NONBLOCK` on the listen socket; io_uring handles async blocking internally |
| Multishot accept terminates unexpectedly | `listen_fd` was closed, or a CQE arrived without `IORING_CQE_F_MORE` | Check `cqe->flags & IORING_CQE_F_MORE`; re-submit the accept SQE whenever the flag is not set |
| `recv` CQE returns `res=0` | Peer closed the connection (EOF) | Handle `res==0` as a closed connection; submit `IORING_OP_CLOSE` for the fd |
| Zero-copy send: buffer corruption after first CQE | Buffer was reused after the first CQE but before the notification CQE | Never reuse a SEND_ZC buffer until the notification CQE (`IORING_CQE_F_NOTIF`) arrives |
| Linked send+close chain: close fires before data fully sent | Short write: `send` returned fewer bytes than requested; close fires immediately | Check `cqe->res < response_len`; re-submit send with remaining bytes before the close SQE |
| Memory leak: `request` structs never freed | REQ_SEND CQE received but `free(req)` is in a branch not taken on error paths | Ensure every code path that receives a CQE for a request struct calls `free(req)` |
| High connection count causes `ENOMEM` | Per-connection heap allocation for large buffers; heap fragmentation under load | Use a pool allocator for `request` structs; use provided buffers to avoid per-connection allocation |

### Diagnose each

```bash
# Monitor accept rate via BPF
bpftrace -e 'tracepoint:syscalls:sys_enter_accept4 { @[comm] = count(); }'

# Monitor io_uring socket ops (13=accept, 26=recv, 27=send)
bpftrace -e '
  tracepoint:io_uring:io_uring_submit_sqe /args->op == 13 || args->op == 26 || args->op == 27/ {
    printf("op=%d\n", args->op);
  }'

# Check for fd leaks (connections not closed)
ls -1 /proc/<pid>/fd | wc -l  # should stay bounded under steady load

# Verify multishot accept is re-armed only on termination
strace -e io_uring_enter -c -p <pid> sleep 5
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the difference between single-shot and multishot `IORING_OP_ACCEPT` — what must userspace do after each completion in each mode?
2. What does `cqe->res == 0` mean for a `IORING_OP_RECV` completion, and how should your connection state machine handle it?
3. Walk through the two-CQE protocol for `IORING_OP_SEND_ZC` — what does each CQE signal, and what must you NOT do between them?
4. Describe the `IOSQE_IO_LINK` chain you would use to send a response and then close the connection — what SQEs, in what order, with what flags?
5. At what payload size does zero-copy send become beneficial, and why is it counterproductive for small sends?
6. Explain the state machine for a single connection in an io_uring HTTP server — name each state and the SQE that drives each transition.
7. How does `SO_REUSEPORT` enable multi-core scaling in an io_uring server without shared state between threads?
8. How many syscalls per request does an io_uring HTTP server make compared to an epoll HTTP server, and what changes with SQPOLL?

➡ Next: Module 06 — io_uring vs epoll Benchmarking: Methodology and SQPOLL
