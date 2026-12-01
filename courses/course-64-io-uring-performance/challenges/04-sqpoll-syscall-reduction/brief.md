# Challenge 04 — SQPOLL: Syscall-Free I/O Submission

## Background

With `IORING_SETUP_SQPOLL`, the kernel spawns `io_sq_thread`, a kernel thread that continuously polls the SQ ring tail pointer. When you advance `sq_tail`, the kernel thread picks up new SQEs without you making a syscall.

This means: for the submission path, **zero syscalls**. The only `io_uring_enter` calls remaining are those waiting for completions (the CQE path).

---

## Your Task

Inside a privileged Docker container (`dojo-uring-sqpoll`):

1. Use the scaffold at `/workspace/` to implement a program that:
   - Opens `io_uring` with `IORING_SETUP_SQPOLL` and `sq_thread_idle = 10000` (10 seconds)
   - Reads a test file 100 times using io_uring (not direct file I/O syscalls)
   - Counts completions and prints `SQPOLL_OK: reads=100`

2. Run the program under `strace -c` and save the syscall summary to `/output/strace.txt`

3. Verify that `io_uring_enter` appears **0 times** in the strace output for submission (only the initial setup and CQE-wait calls are expected)

---

## Environment

```bash
docker exec -it dojo-uring-sqpoll bash
ls /workspace/
# main.c   Makefile
```

The `/output/` directory is bind-mounted to `~/.kube-dojo-work/io-uring-performance/04-sqpoll-syscall-reduction/`.

---

## Expected strace output pattern

After implementing and running with `strace -c ./sqpoll_reader 2> /output/strace.txt`:

```
% time     seconds  usecs/call     calls    errors syscall
──────────────────────────────────────────────────────────
 ...
  XX.XX    X.XXXXXX        XXX         1            io_uring_setup
  XX.XX    X.XXXXXX        XXX         1            io_uring_register
  XX.XX    X.XXXXXX        XXX       100            io_uring_enter   <- only GET_EVENTS waits
```

**Key insight**: with SQPOLL, the `io_uring_enter` calls you see are the CQE waits (`IORING_ENTER_GETEVENTS`), not submissions. The SQ polling thread processes SQEs without any `io_uring_enter` from your process.

---

## Verifying

```bash
# From host
bash courses/course-64-io-uring-performance/challenges/04-sqpoll-syscall-reduction/verify.sh
```
