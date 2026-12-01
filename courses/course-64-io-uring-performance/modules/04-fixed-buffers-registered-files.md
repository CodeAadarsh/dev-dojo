# Fixed Buffers & Registered Files: Eliminating Per-Call Overhead

Every `read()` or `recv()` syscall in a standard io_uring setup requires the kernel to:
1. Translate the userspace buffer address into kernel page structures (`get_user_pages`)
2. Pin those pages in physical memory (prevent page reclaim during DMA)
3. After the I/O, unpin them

At 500K reads/second, this pinning overhead alone is measurable. Fixed buffers eliminate it by pinning pages once at registration time, amortizing the cost across the lifetime of the io_uring instance.

---

## io_uring_register(2): The Registration Interface

```c
int io_uring_register(int fd, unsigned opcode, void *arg, unsigned nr_args);
```

`fd`: the io_uring file descriptor from `io_uring_setup`.

Registration opcodes:

```text
IORING_REGISTER_BUFFERS     — register fixed buffers (iovec array)
IORING_UNREGISTER_BUFFERS   — release registered buffers
IORING_REGISTER_FILES       — register fixed file descriptors
IORING_UNREGISTER_FILES     — release registered files
IORING_REGISTER_EVENTFD     — register eventfd for CQ notification
IORING_UNREGISTER_EVENTFD   — unregister eventfd
IORING_REGISTER_FILES_UPDATE — replace entries in registered file table
IORING_REGISTER_PROBE       — query supported opcodes
IORING_REGISTER_BUFFERS2    — extended buffer registration (kernel 5.13+)
IORING_REGISTER_PBUF_RING   — provided buffer ring (kernel 5.19+)
```

---

## Fixed Buffer Registration

### Registration

```c
#define NUM_BUFS  8
#define BUF_SIZE  65536  // 64KB each

// Allocate aligned buffers (page-aligned for best performance)
void *bufs[NUM_BUFS];
struct iovec iovecs[NUM_BUFS];

for (int i = 0; i < NUM_BUFS; i++) {
    posix_memalign(&bufs[i], 4096, BUF_SIZE);
    iovecs[i].iov_base = bufs[i];
    iovecs[i].iov_len  = BUF_SIZE;
}

// Register all buffers with the kernel once
int ret = io_uring_register_buffers(&ring, iovecs, NUM_BUFS);
if (ret < 0) {
    perror("io_uring_register_buffers");
    // ENOMEM: too much memory to pin; reduce NUM_BUFS or BUF_SIZE
    // EFAULT: bad pointer
    // EINVAL: iov_len == 0 or iov_base not aligned
}
```

After registration, the kernel pins all pages for all registered buffers. This is a one-time cost.

### Using Fixed Buffers

Use `IORING_OP_READ_FIXED` / `IORING_OP_WRITE_FIXED` instead of `IORING_OP_READ` / `IORING_OP_WRITE`:

```c
struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);

// Read into registered buffer index 2
io_uring_prep_read_fixed(sqe,
    fd,            // file descriptor
    bufs[2],       // must be the exact pointer from iovecs[2].iov_base
    BUF_SIZE,      // must not exceed iovecs[2].iov_len
    0,             // file offset
    2);            // buf_index: which registered buffer (0-based)

io_uring_sqe_set_data(sqe, (void *)(uintptr_t)2);
io_uring_submit(&ring);
```

The kernel uses `buf_index` to look up the pre-pinned pages directly. No `get_user_pages` on the hot path.

### liburing helpers

```c
// Register
io_uring_register_buffers(&ring, iovecs, NUM_BUFS);

// Prep fixed read/write
io_uring_prep_read_fixed(sqe, fd, buf, len, offset, buf_index);
io_uring_prep_write_fixed(sqe, fd, buf, len, offset, buf_index);

// Unregister
io_uring_unregister_buffers(&ring);
```

---

## Registered Files

The same principle applies to file descriptors. Every io_uring operation normally calls `fdget()` which atomically increments the file's reference count — a contended atomic on multi-threaded workloads.

### Registration

```c
int fds[4] = {sock0, sock1, sock2, sock3};

// Register the fd table
io_uring_register_files(&ring, fds, 4);
```

The kernel stores references to the underlying `struct file *` for each fd. Future SQEs with `IOSQE_FIXED_FILE` skip `fdget()` entirely.

### Usage

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_recv(sqe, 1, buf, len, 0);  // fd=1 means fds[1]=sock1
io_uring_sqe_set_flags(sqe, IOSQE_FIXED_FILE);
```

### Updating the fixed file table

Adding or replacing files without full re-registration:

```c
struct io_uring_files_update update = {
    .offset = 2,       // start at index 2
    .fds    = &new_fd, // replace index 2 with new_fd
};
io_uring_register(ring_fd, IORING_REGISTER_FILES_UPDATE, &update, 1);
```

Use `IORING_REGISTER_FILES_UPDATE` to register new connections as they arrive without locking the entire fd table.

---

## Provided Buffers: Dynamic Buffer Selection

Fixed buffers have a limitation: you must tell the kernel which buffer index to use in the SQE. For `accept`/`recv` patterns, you do not know which socket will produce data first, so you cannot pre-assign buffers.

**Provided buffers** (kernel 5.7+) let the kernel pick a buffer from a pool when data arrives:

```c
// Set up a buffer pool in group 0
struct io_uring_buf_reg reg = {
    .ring_addr  = (uint64_t)buf_ring,  // struct io_uring_buf_ring mmap'd
    .ring_entries = NUM_BUFS,
    .bgid = 0,                          // buffer group ID
};
io_uring_register(ring_fd, IORING_REGISTER_PBUF_RING, &reg, 1);

// Submit recv with buffer selection
sqe = io_uring_get_sqe(&ring);
io_uring_prep_recv(sqe, fd, NULL, BUF_SIZE, 0);  // NULL addr
sqe->buf_group = 0;                                // from group 0
io_uring_sqe_set_flags(sqe, IOSQE_BUFFER_SELECT);

// CQE will have IORING_CQE_F_BUFFER set, and
// (cqe->flags >> IORING_CQE_BUFFER_SHIFT) is the buffer index used
```

This enables a zero-copy server pattern: kernel writes socket data directly into a pre-allocated pool buffer, CQE tells you which buffer has the data.

---

## Performance Impact

Benchmarks (io_uring authors, NVMe SSD, io_uring 5.1):

| Operation | Regular | Fixed buffers | Improvement |
|-----------|---------|---------------|-------------|
| Random 4KB reads | 450K IOPS | 520K IOPS | +15% |
| Sequential 64KB reads | 3.1 GB/s | 3.4 GB/s | +10% |
| 8KB reads, 32 depth | 380K IOPS | 430K IOPS | +13% |

The improvement is larger for many small operations (high `get_user_pages` overhead) and smaller for fewer large operations.

---

## Limits

```bash
# Maximum locked memory for io_uring fixed buffers
ulimit -l              # in KB; default often 8192 KB (8MB)

# Raise for large fixed buffer registrations
ulimit -l unlimited    # or set via /etc/security/limits.conf
# Or in containers: --ulimit memlock=<bytes>:<bytes>

# Kernel-side limit: RLIMIT_MEMLOCK
# Each registered buffer page counts against RLIMIT_MEMLOCK
```

If `io_uring_register_buffers` returns `ENOMEM`, either reduce buffer size or raise `RLIMIT_MEMLOCK`.

---

## Combined Pattern: Fixed Files + Fixed Buffers + Linked SQEs

The most efficient pipeline for a file copy:

```c
// Registered: fds[0]=in_fd, fds[1]=out_fd
// Registered buffers: buf_index=0 → iovecs[0]

// Read from registered file into registered buffer
sqe = io_uring_get_sqe(&ring);
io_uring_prep_read_fixed(sqe, 0, bufs[0], BUF_SIZE, 0, 0);
io_uring_sqe_set_flags(sqe, IOSQE_FIXED_FILE | IOSQE_IO_LINK);
io_uring_sqe_set_data(sqe, REQ_READ);

// Write from same registered buffer to registered output fd
sqe = io_uring_get_sqe(&ring);
io_uring_prep_write_fixed(sqe, 1, bufs[0], BUF_SIZE, 0, 0);
io_uring_sqe_set_flags(sqe, IOSQE_FIXED_FILE);
io_uring_sqe_set_data(sqe, REQ_WRITE);

io_uring_submit(&ring);
// Two operations: zero page pinning overhead, zero fdget() cost, one syscall
```

This is what a database WAL writer looks like in production.

---

## Summary

| Mechanism | What it eliminates | Setup cost |
|-----------|-------------------|------------|
| Fixed buffers | `get_user_pages` + page pin per op | `mlock` on registration |
| Registered files | `fdget()` reference count per op | Minor (pointer table) |
| Provided buffers | Pre-assignment of buffer to socket | PBUF ring mmap |
| All three combined | Per-operation kernel overhead approaches zero | Upfront registration |
