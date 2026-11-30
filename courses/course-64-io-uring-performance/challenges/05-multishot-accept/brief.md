# Challenge 05 — Multishot Accept: One SQE, Many Connections

## Background

Standard `IORING_OP_ACCEPT` is single-shot: after each accepted connection, the SQE is consumed and you must submit a new one. With `IORING_ACCEPT_MULTISHOT` (kernel 5.19+), one SQE stays armed and the kernel posts a new CQE for each incoming connection. The SQE is only cancelled when you explicitly cancel it or when an error occurs.

The difference:

```text
Single-shot:                    Multishot:
─────────────────────────       ─────────────────────────
submit accept SQE               submit accept SQE (once)
  wait for CQE (conn 1)           wait for CQE (conn 1) → IORING_CQE_F_MORE set
  handle conn 1                   handle conn 1
  submit accept SQE               wait for CQE (conn 2) → IORING_CQE_F_MORE set
  wait for CQE (conn 2)           handle conn 2
  ...                             ... (SQE stays armed)
```

---

## Your Task

The scaffold at `~/.kube-dojo-work/io-uring-performance/05-multishot-accept/` contains an HTTP server scaffold. Implement:

1. `io_uring_prep_multishot_accept()` to arm the accept SQE once
2. Event loop that handles:
   - Accept CQE: spawn a recv SQE for the new fd
   - Recv CQE: send HTTP 200 response, then close
   - Re-arm accept only if `IORING_CQE_F_MORE` is NOT set (error/cancelled)
3. After 5 connections are served, print `MULTISHOT_OK: served=5` and exit

---

## Setup

```bash
bash courses/course-64-io-uring-performance/challenges/05-multishot-accept/setup.sh
cd ~/.kube-dojo-work/io-uring-performance/05-multishot-accept/
make
./server &
# Test with curl
curl -s http://localhost:9080/
```

---

## Verifying

```bash
bash courses/course-64-io-uring-performance/challenges/05-multishot-accept/verify.sh
```
