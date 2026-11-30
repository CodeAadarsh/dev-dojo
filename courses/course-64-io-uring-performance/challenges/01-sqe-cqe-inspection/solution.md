# Solution — SQE/CQE Inspection

## Step 1: Run setup

```bash
bash courses/course-64-io-uring-performance/challenges/01-sqe-cqe-inspection/setup.sh
```

## Step 2: Enter the container

```bash
docker exec -it dojo-uring-probe bash
cd /workspace
```

## Step 3: Fill in main.c

The completed program:

```c
#include <stdio.h>
#include <stdlib.h>
#include <liburing.h>

int main(void) {
    struct io_uring ring;

    if (io_uring_queue_init(8, &ring, 0) < 0) {
        perror("io_uring_queue_init");
        return 1;
    }

    struct io_uring_probe *probe = io_uring_get_probe_ring(&ring);
    if (!probe) {
        fprintf(stderr, "io_uring_get_probe_ring failed\n");
        io_uring_queue_exit(&ring);
        return 1;
    }

    for (int op = 0; op <= probe->last_op; op++) {
        if (io_uring_opcode_supported(probe, op)) {
            printf("SUPPORTED: %d\n", op);
        }
    }

    io_uring_free_probe(probe);
    io_uring_queue_exit(&ring);
    return 0;
}
```

## Step 4: Build and run

```bash
make
./probe > /output/probe.txt
cat /output/probe.txt
```

Expected output (Linux 5.15 — values may vary by kernel):

```
SUPPORTED: 0
SUPPORTED: 1
SUPPORTED: 2
SUPPORTED: 3
SUPPORTED: 4
SUPPORTED: 5
SUPPORTED: 6
...
SUPPORTED: 22
SUPPORTED: 23
...
```

## Step 5: Verify

```bash
# From host
bash courses/course-64-io-uring-performance/challenges/01-sqe-cqe-inspection/verify.sh
```

## Explanation

`io_uring_get_probe_ring()` calls `io_uring_register(IORING_REGISTER_PROBE)`. The kernel fills a `struct io_uring_probe` where each `ops[n].flags` has `IO_URING_OP_SUPPORTED` set if the kernel supports that opcode.

`last_op` is the highest opcode the kernel knows about (increases with kernel versions as new opcodes are added). On Linux 5.15, `last_op` is typically around 46. On 6.x kernels it exceeds 60.

The flag: `KUBE{sqe_cqe_rings_the_kernel_interface}`
