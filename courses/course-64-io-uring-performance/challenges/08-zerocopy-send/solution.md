# Solution — Zero-Copy Send

## Completed main.c (key sections)

```c
/* TODO 1 */
if (io_uring_queue_init(QUEUE_DEPTH, &ring, 0) < 0) {
    perror("io_uring_queue_init");
    return 1;
}

/* TODO 2 */
struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
io_uring_prep_send_zc(sqe, client_fd, send_buf, BUF_SIZE, 0, 0);
io_uring_sqe_set_data64(sqe, REQ_SEND);
io_uring_submit(&ring);

/* TODO 3 */
int bytes_sent = 0;
int got_notif  = 0;
int cqe_count  = 0;

while (!got_notif) {
    struct io_uring_cqe *cqe;
    io_uring_wait_cqe(&ring, &cqe);
    cqe_count++;

    if (cqe->flags & IORING_CQE_F_NOTIF) {
        got_notif = 1;
    } else if (io_uring_cqe_get_data64(cqe) == REQ_SEND) {
        if (cqe->res < 0) {
            fprintf(stderr, "SEND_ZC error: %d (%s)\n", -cqe->res, strerror(-cqe->res));
            io_uring_cqe_seen(&ring, cqe);
            return 1;
        }
        bytes_sent = cqe->res;
    }

    io_uring_cqe_seen(&ring, cqe);
}

printf("ZC_OK: sent=%d cqes=%d\n", bytes_sent, cqe_count);
```

## Run

```bash
docker exec -it dojo-uring-zc bash
cd /workspace
make
./zc_send
# ZC_OK: sent=1048576 cqes=2
```

## Two-CQE protocol explained

```text
io_uring_submit (SEND_ZC)
         │
         ▼ (kernel maps send_buf pages into TX path, no copy)
CQE #1: res=1048576, flags=IORING_CQE_F_MORE
        ↑ data has been handed to TCP, still referenced by kernel
        ↑ DO NOT free send_buf

         ▼ (TCP layer processes data, skb freed, pages unpinned)
CQE #2: res=0, flags=IORING_CQE_F_NOTIF
        ↑ kernel is done with the buffer pages
        ↑ SAFE to free send_buf
```

## Why the kernel sends two CQEs

The first CQE tells you the send succeeded (or failed). But the kernel still holds a reference to your pages (they are mapped into the socket's TX sk_buff chain). Until the sk_buff is freed (after ACK or after the data leaves the NIC), the pages must stay resident.

The notification CQE is the kernel saying "I dropped the last reference to your pages." This is the buffer-ready-to-reuse signal.

## Common mistakes

1. **Freeing buffer after first CQE**: the kernel may still have your pages mapped. This causes use-after-free in the kernel — silent corruption or crash.

2. **Expecting one CQE**: looping on a single `io_uring_wait_cqe` and exiting will never see the notification. Always wait for `IORING_CQE_F_NOTIF`.

3. **Using SEND_ZC for small buffers**: the kernel may fall back to copying for small sends. The two-CQE protocol still applies but the performance benefit is gone. Use regular SEND for < 10KB.

## Flag

`KUBE{zerocopy_send_notification_cqe}`
