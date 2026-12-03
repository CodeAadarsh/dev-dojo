# Linux I/O Models: From Blocking to io_uring

In 2018, Cloudflare's HTTP/3 proxy was spending 35% of CPU time inside the kernel just transitioning between `epoll_wait`, `recvmsg`, and `sendmsg`. Each connection required two or three syscalls per packet exchange. At 1M active connections, `strace -c` showed the process executing 400K syscalls per second — not because the network was slow, but because the I/O API itself was the bottleneck. This module traces the full history from blocking reads to io_uring, explaining the specific problem each generation solved and what it left unsolved.

---

## Blocking I/O: The Default Mental Model

```c
int fd = open("/data/file", O_RDONLY);
char buf[4096];
ssize_t n = read(fd, buf, sizeof(buf));  // thread blocks here
```

`read()` enters the kernel via syscall. If data is in the page cache, it copies bytes and returns immediately. If not, the kernel puts the thread into `TASK_UNINTERRUPTIBLE` state, queues an I/O request to the block layer, and the thread sleeps until the DMA completes.

For one file, this is fine. For 10,000 connections, it is a catastrophe: you need 10,000 threads. At 8MB stack per thread, that is 80GB of virtual memory. Context switches between threads cost 1–5µs. The OS scheduler becomes the bottleneck.

---

## Non-blocking I/O and O_NONBLOCK

```c
int fd = socket(AF_INET, SOCK_STREAM, 0);
fcntl(fd, F_SETFL, O_NONBLOCK);

ssize_t n = recv(fd, buf, sizeof(buf), 0);
// Returns immediately: n > 0 (data), n == -1 && errno == EAGAIN (no data yet)
```

With `O_NONBLOCK`, syscalls return `EAGAIN` instead of blocking. The application must retry. A tight retry loop burns 100% CPU for no work. This is called a **busy-wait loop** — usable only if latency is the only concern and you have dedicated CPU cores.

---

## select(2) and poll(2): Level-Triggered Readiness

```c
fd_set rfds;
FD_ZERO(&rfds);
FD_SET(sock1, &rfds);
FD_SET(sock2, &rfds);
// rfds is copied into the kernel on every call
select(max_fd + 1, &rfds, NULL, NULL, NULL);
```

`select` lets one thread wait on multiple file descriptors. The kernel scans every fd in the set, checks readiness, then returns. Problems:

| Issue | Detail |
|-------|--------|
| O(n) scan | Kernel rescans the entire fd\_set even if only one fd is ready |
| fd limit | `FD_SETSIZE` is 1024 on most systems — not extensible without recompilation |
| Copy cost | The entire bitfield is copied kernel↔userspace on every call |
| Re-arm | After select returns, you must rebuild the fd\_set and call select again |

`poll(2)` fixes the 1024 limit by using an array of `pollfd` structs, but retains the O(n) scan and the copy cost on every call.

---

## epoll(7): O(1) Readiness Notification

epoll (Linux 2.5.44, 2002) introduced a **kernel-resident watch set**. The application registers interests once; the kernel delivers events without rescanning.

```c
int epfd = epoll_create1(0);

struct epoll_event ev = {
    .events = EPOLLIN | EPOLLET,   // ET = edge-triggered
    .data.fd = sock
};
epoll_ctl(epfd, EPOLL_CTL_ADD, sock, &ev);   // register once

struct epoll_event events[128];
int n = epoll_wait(epfd, events, 128, -1);    // block until events arrive
// n events are ready
```

### Edge-triggered vs level-triggered

| Mode | When epoll\_wait returns | Risk |
|------|--------------------------|------|
| Level-triggered (LT) | As long as fd is readable | epoll\_wait keeps firing until buffer is drained |
| Edge-triggered (ET) | Only on the transition from not-ready to ready | Must drain completely or miss events; use `while (recv(...) > 0)` |

### Why epoll is fast

The kernel uses a **red-black tree** to index registered fds and a **wait queue** per fd. When the network stack receives a packet, it traverses the fd's wait queue and adds an entry to the epoll's **ready list**. `epoll_wait` just drains that list — O(1) per returned event.

### What epoll cannot do

1. **File I/O**: regular files always report ready; real async file I/O requires aio or thread pools
2. **Syscall overhead**: every `recv`/`send` is still a separate syscall entering the kernel
3. **Stateful per-operation data**: epoll events carry a 64-bit `data` union, nothing else
4. **Linked operations**: you cannot say "recv, then send without going back to userspace"

---

## POSIX AIO: The Failed Async I/O Standard

POSIX AIO (`aio_read`, `aio_write`) was designed for async file I/O. Linux implemented it in glibc using threads — not real kernel async I/O. Each `aio_read` spawned a thread from a pool, that thread called `pread`, then posted a signal or wrote to a pipe.

```c
struct aiocb cb = {
    .aio_fildes = fd,
    .aio_buf    = buf,
    .aio_nbytes = sizeof(buf),
    .aio_offset = 0
};
aio_read(&cb);
// ... poll with aio_error(&cb) or use sigevent notification
```

**Problems:**
- glibc POSIX AIO → thread pool hidden behind the API, so "async" hides thread blocking
- Linux kernel AIO (`io_submit`) worked for O_DIRECT files only, not sockets
- No completion queue — polling `aio_error` or waiting on a signal is expensive
- No batching: each operation is a separate syscall

---

## io_uring: The Root Cause Fix (Linux 5.1, May 2019)

Jens Axboe (block layer maintainer) designed io_uring to solve the structural problem: **every I/O operation requires at least one syscall entering the kernel**, even if the kernel could have done the work without being interrupted.

The core insight: share a ring buffer between userspace and kernel. Userspace writes operation descriptors into the **Submission Queue (SQ)**; the kernel processes them and writes results into the **Completion Queue (CQ)**. For many workloads, no syscall is needed at all.

```text
  Userspace                       Kernel
  ─────────────────────────────────────────────────────
  io_uring_setup() ──syscall──►  allocates SQ/CQ rings
                               mmap'd into userspace
  
  io_uring_enter() ──syscall──►  processes SQEs,
  (optional — SQPOLL skips)      posts CQEs
  
  SQE ring ◄─── shared memory ───► SQ array
  CQE ring ◄─── shared memory ───► CQ array
```

### Kernel version requirements

| Feature | Minimum kernel |
|---------|---------------|
| io_uring base (read, write, fsync) | 5.1 |
| Fixed buffers, registered files | 5.1 |
| SQPOLL | 5.1 |
| IORING_OP_ACCEPT, IORING_OP_RECV, IORING_OP_SEND | 5.5 |
| Multishot accept | 5.19 |
| IORING_OP_SEND_ZC (zero-copy) | 6.0 |
| io_uring with network namespaces | 5.7+ |

Ubuntu 22.04 ships kernel 5.15 (backported to 5.15-HWE). Ubuntu 24.04 ships 6.8. The challenges in this course run on Ubuntu 22.04 (kernel 5.15) for all features except zero-copy send, which checks the host kernel version.

---

## Syscall Count Comparison

A simple echo server handling 10,000 requests:

| I/O model | Syscalls per request | Notes |
|-----------|---------------------|-------|
| Blocking threads | ~3 (accept, recv, send) | Plus context switch overhead |
| epoll + non-blocking | ~4 (epoll\_wait, accept, recv, send) | epoll\_wait often batches |
| io\_uring (default) | 1 (io\_uring\_enter for submit+wait) | Batches many operations |
| io\_uring + SQPOLL | 0 | Kernel thread polls SQ |

---

## The VFS Bottleneck for Async File I/O

Before io_uring, there was no good async interface for regular files. The workarounds:

1. **Thread pool + blocking read**: Apache's model; thread context switch cost per request
2. **O_DIRECT + Linux AIO (io_submit)**: bypasses page cache, complex alignment requirements, doesn't work for sockets
3. **sendfile(2)**: efficient for file-to-socket, but not composable

io_uring unifies file and network I/O under one submission/completion model. The same ring handles:
- File reads/writes (with or without O_DIRECT)
- Socket accept/connect/recv/send
- Splice, tee, fsync, fallocate
- Timeouts, cancel, nop

This unification is why Tokio and Glommio moved to io_uring backends: one polling loop, one completion mechanism, everything async.

---

## Summary

```text
1960s  blocking read/write     — simple, one thread per fd
1994   O_NONBLOCK + poll       — one thread, many fds, O(n) scan
2002   epoll                   — O(1) readiness, still one syscall per I/O op
2003   POSIX AIO (glibc)       — hidden threads, only files, broken for sockets
2019   io_uring (Linux 5.1)    — shared ring, batch submission, 0 syscalls with SQPOLL
                                 unified file + network + storage I/O
```

The next module dissects the ring buffer layout: SQE and CQE structure fields, the mmap offsets, and the memory ordering guarantees that make it safe without locks.

---

## Debugging Linux I/O Model Selection

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `epoll_wait` returns `ENOSYS` | Very old kernel (<2.5.44) | Check `uname -r`; upgrade kernel or fall back to `select`/`poll` |
| `select` returns nothing despite data available | fd >= `FD_SETSIZE` (1024) | Switch to `poll` or `epoll`; increase `FD_SETSIZE` as a temporary workaround |
| `O_NONBLOCK` recv burns 100% CPU | Busy-wait loop with no yield | Add `epoll_wait` between retries; a tight O_NONBLOCK loop is not a valid async model |
| POSIX `aio_read` appears synchronous | glibc POSIX AIO uses a hidden thread pool — it IS synchronous under the hood | Use Linux kernel AIO (`io_submit`) with `O_DIRECT` for files, or io_uring for unified async |
| `io_uring_setup` returns `ENOSYS` | Kernel version < 5.1 | Check `uname -r`; io_uring requires Linux 5.1+; Ubuntu 22.04 ships 5.15 |
| `io_uring_setup` returns `EPERM` | Running in a container with seccomp blocking `io_uring_setup` | Check seccomp profile; add `io_uring_setup`, `io_uring_enter`, `io_uring_register` to the allowlist |
| Regular file fd always returns EPOLLIN immediately | epoll does not support real async for regular files; they always report ready | Use io_uring or a thread pool for regular file I/O; epoll is designed for sockets and pipes |

### Diagnose each

```bash
# Check kernel version for io_uring support
uname -r   # need 5.1+ for base, 5.5+ for sockets, 5.19+ for multishot

# Count epoll_wait calls per second
perf stat -e syscalls:sys_enter_epoll_wait -p <pid> sleep 5

# Check if io_uring syscalls are blocked by seccomp
strace -e io_uring_setup,io_uring_enter,io_uring_register ./myapp 2>&1 | head -5
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain why a server with 10,000 connections cannot use blocking I/O with one thread per connection — what resource limits make this impractical?
2. What does `O_NONBLOCK` do when `recv` is called and no data is available, and why is a pure busy-wait loop unacceptable?
3. Describe the two modes of `epoll` (edge-triggered vs level-triggered) and explain the bug you get if you use ET but only partially drain the socket buffer.
4. Why does `epoll_ctl(EPOLL_CTL_ADD)` need to be called only once, while `select` requires the entire fd set to be rebuilt on every call?
5. What is the fundamental problem with POSIX AIO as implemented in glibc on Linux, and why does it not achieve true kernel-level async I/O?
6. State the kernel version requirement for base io_uring support and name two additional features that require later kernels.
7. How does io_uring reduce syscall overhead compared to epoll for the same number of I/O operations — what is the minimum syscall count per request with SQPOLL enabled?
8. What is the VFS bottleneck for async file I/O, and how does io_uring solve it by unifying file and network I/O under one model?

➡ Next: Module 02 — io_uring Architecture: Rings, Structures, and Setup
