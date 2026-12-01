# Challenge 08 — Zero-Copy Send: IORING_OP_SEND_ZC

## Background

A standard TCP `send()` copies data from userspace into the kernel socket send buffer. For large payloads (> 10KB), this copy is measurable. `IORING_OP_SEND_ZC` (zero-copy send, kernel 6.0+) maps the userspace pages directly into the kernel's network stack — the copy is eliminated.

**The two-CQE protocol:**

```text
io_uring_submit (SEND_ZC SQE)
         │
         ▼
CQE #1: res = bytes sent, flags has IORING_CQE_F_MORE set
        → data is in-flight in the kernel network stack
        → DO NOT reuse/free the buffer yet

CQE #2: res = 0, flags has IORING_CQE_F_NOTIF set
        → kernel is done with the buffer
        → SAFE to reuse/free the buffer now
```

---

## Your Task

Inside a privileged Docker container (`dojo-uring-zc`):

1. Set up a loopback TCP connection (server + client on 127.0.0.1)
2. Use `IORING_OP_SEND_ZC` to send a 1MB buffer from client to server
3. Wait for both CQEs (the send CQE and the notification CQE)
4. Print `ZC_OK: sent=<N>` after the notification arrives

The scaffold is at `/workspace/main.c`.

---

## Kernel Version Note

`IORING_OP_SEND_ZC` requires kernel 6.0+. The challenge container runs Ubuntu 24.04 (kernel 6.8) for this reason. The verifier checks the kernel version — if it is < 6.0, it prints `SKIP: kernel < 6.0` and passes without running the program.

---

## Setup

```bash
bash courses/course-64-io-uring-performance/challenges/08-zerocopy-send/setup.sh
docker exec -it dojo-uring-zc bash
cd /workspace
make
./zc_send
```

---

## Verifying

```bash
bash courses/course-64-io-uring-performance/challenges/08-zerocopy-send/verify.sh
```
