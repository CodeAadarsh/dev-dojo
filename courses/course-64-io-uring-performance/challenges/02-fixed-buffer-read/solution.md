# Solution — Fixed Buffer Read

## Completed main.c

```c
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/mman.h>
#include <liburing.h>

#define BUF_SIZE    65536
#define QUEUE_DEPTH 8

int main(int argc, char *argv[]) {
    if (argc < 2) {
        fprintf(stderr, "Usage: %s <file>\n", argv[0]);
        return 1;
    }

    struct io_uring ring;

    /* TODO 1 */
    if (io_uring_queue_init(QUEUE_DEPTH, &ring, 0) < 0) {
        perror("io_uring_queue_init");
        return 1;
    }

    /* TODO 2 */
    void *buf = NULL;
    if (posix_memalign(&buf, 4096, BUF_SIZE) != 0) {
        perror("posix_memalign");
        return 1;
    }
    struct iovec iov = { .iov_base = buf, .iov_len = BUF_SIZE };
    if (io_uring_register_buffers(&ring, &iov, 1) < 0) {
        perror("register_buffers");
        return 1;
    }

    /* TODO 3 */
    int fd = open(argv[1], O_RDONLY);
    if (fd < 0) {
        perror("open");
        return 1;
    }
    struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
    io_uring_prep_read_fixed(sqe, fd, buf, BUF_SIZE, 0, 0);
    io_uring_submit(&ring);

    /* TODO 4 */
    struct io_uring_cqe *cqe;
    io_uring_wait_cqe(&ring, &cqe);
    int bytes_read = cqe->res;
    if (bytes_read < 0) {
        fprintf(stderr, "read_fixed error: %d\n", -bytes_read);
        return 1;
    }
    printf("READ_FIXED: %d bytes\n", bytes_read);
    ((char *)buf)[bytes_read] = '\0';
    printf("%s", (char *)buf);
    io_uring_cqe_seen(&ring, cqe);

    close(fd);
    io_uring_unregister_buffers(&ring);
    io_uring_queue_exit(&ring);
    free(buf);
    return 0;
}
```

## Build and run

```bash
cd ~/.kube-dojo-work/io-uring-performance/02-fixed-buffer-read/
make
./solution test.txt
# READ_FIXED: 102 bytes
# io_uring fixed buffer read challenge
# ...
```

## Why fixed buffers are faster

Standard `IORING_OP_READ` calls `get_user_pages()` on every request, which:
1. Walks page tables to find the physical pages
2. Increments each page's reference count
3. Pins them against reclaim
4. After I/O: decrements reference counts (unpins)

For 500K reads/second, this is ~2M atomic operations per second just for page pinning.

Fixed buffers do this once at `io_uring_register_buffers()` time. The kernel stores the pinned pages in a `struct io_mapped_ubuf`. Each `READ_FIXED` looks up `ring->user_bufs[buf_index]` — a simple array lookup.

## Flag

`KUBE{fixed_buffers_bypass_per_call_overhead}`
