# Solution — Linked SQE Chain

## Completed main.c (key sections)

```c
/* TODO 1 */
struct io_uring_sqe *sqe1 = io_uring_get_sqe(&ring);
io_uring_prep_read(sqe1, in_fd, buf, BUF_SIZE, 0);
io_uring_sqe_set_flags(sqe1, IOSQE_IO_LINK);
io_uring_sqe_set_data64(sqe1, 1);

/* TODO 2 */
struct io_uring_sqe *sqe2 = io_uring_get_sqe(&ring);
io_uring_prep_write(sqe2, out_fd, buf, BUF_SIZE, 0);
io_uring_sqe_set_data64(sqe2, 2);

/* TODO 3 */
io_uring_submit(&ring);

/* TODO 4 */
struct io_uring_cqe *cqe;
int read_res = 0, write_res = 0;

for (int i = 0; i < 2; i++) {
    io_uring_wait_cqe(&ring, &cqe);
    if (io_uring_cqe_get_data64(cqe) == 1)
        read_res = cqe->res;
    else
        write_res = cqe->res;
    io_uring_cqe_seen(&ring, cqe);
}

if (read_res < 0 || write_res < 0) {
    fprintf(stderr, "chain error: read=%d write=%d\n", read_res, write_res);
    return 1;
}
printf("CHAIN_OK: read=%d write=%d\n", read_res, write_res);
```

## How the chain works

```text
io_uring_submit(&ring)
         │
         ▼
  Kernel SQ thread picks up sqe1 (READ, IOSQE_IO_LINK)
         │
         ▼
  sqe1 completes (read N bytes into buf)
         │
         ▼  (link fires: kernel starts sqe2 automatically)
  Kernel starts sqe2 (WRITE buf to out_fd)
         │
         ▼
  Two CQEs posted to CQ ring
```

## Important: write length vs read result

The scaffold uses `BUF_SIZE` for the write length. This is intentional for the linked approach — you do not know the byte count at SQE preparation time. The write will write up to `BUF_SIZE` bytes; the actual bytes written (cqe->res for the write) will equal the bytes in the file.

An alternative: use two separate `io_uring_submit` calls:
1. Submit read SQE, wait for read CQE
2. Use `read_res` as length for write SQE, submit and wait

The linked approach is a single syscall. The two-call approach is two syscalls but lets you use the exact byte count.

## Flag

`KUBE{linked_sqes_chain_ops_without_syscalls}`
