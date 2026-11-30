# Solution — SQPOLL Syscall Reduction

## Completed main.c

```c
/* TODO 1 */
memset(&params, 0, sizeof(params));
params.flags = IORING_SETUP_SQPOLL;
params.sq_thread_idle = 10000;

int ret = io_uring_queue_init_params(QUEUE_DEPTH, &ring, &params);
if (ret < 0) {
    perror("io_uring_queue_init_params");
    return 1;
}

/* TODO 2 */
for (int i = 0; i < ITERATIONS; i++) {
    struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
    if (!sqe) {
        struct io_uring_cqe *cqe;
        io_uring_wait_cqe(&ring, &cqe);
        io_uring_cqe_seen(&ring, cqe);
        completed++;
        sqe = io_uring_get_sqe(&ring);
    }
    io_uring_prep_read(sqe, fd, buf, BUF_SIZE, 0);
    io_uring_sqe_set_data64(sqe, i);
    io_uring_submit(&ring);
}

/* TODO 3 */
while (completed < ITERATIONS) {
    struct io_uring_cqe *cqe;
    io_uring_wait_cqe(&ring, &cqe);
    if (cqe->res < 0) {
        fprintf(stderr, "read error: %d\n", cqe->res);
    }
    io_uring_cqe_seen(&ring, cqe);
    completed++;
}
printf("SQPOLL_OK: reads=%d\n", completed);
```

## Run under strace

```bash
docker exec -it dojo-uring-sqpoll bash
cd /workspace
make
strace -c ./sqpoll_reader 2> /output/strace.txt
cat /output/strace.txt
```

## Expected strace output (approximate)

```
% time     seconds  usecs/call     calls    errors syscall
──────────────────────────────────────────────────────────
 65.23    0.002340        23       100            io_uring_enter
  8.11    0.000290       290         1            io_uring_setup
  ...
```

**Key observation**: `io_uring_enter` is called ~100 times (one per `io_uring_wait_cqe`), but NOT ~200 times. Without SQPOLL, `io_uring_submit` calls `io_uring_enter` for each submission too, giving ~200 calls total.

## Why SQPOLL eliminates submission syscalls

liburing's `io_uring_submit()` checks the ring's `sq.kflags`:
```c
if (!(sq->kflags & IORING_SQ_NEED_WAKEUP)) {
    // sq_thread is running: just advance sq_tail, no syscall
    return sqe_count;
}
// sq_thread is sleeping: must wake it via io_uring_enter
io_uring_enter(..., IORING_ENTER_SQ_WAKEUP, ...);
```

As long as the sq_thread is active (within `sq_thread_idle` ms), submission requires no syscall. The kernel thread sees the advanced `sq_tail` via shared memory.

## Flag

`KUBE{sqpoll_thread_zero_syscall_io}`
