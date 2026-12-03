# io_uring Architecture: Rings, Structures, and Setup

The io_uring paper by Jens Axboe opens with a constraint: on a modern NVMe SSD at 10M IOPS, a 1µs syscall overhead per operation consumes the entire I/O budget in syscall overhead alone. The ring design exists to make the common path — submitting work, collecting completions — a pure memory operation. This module walks the data structures in detail.

---

## High-Level Architecture

```text
  Process address space                 Kernel
  ───────────────────────               ──────────────────────────────────
  
  SQ Ring (mmap IORING_OFF_SQ_RING)
  ┌─────────────────────────────┐       ┌────────────────────────────────┐
  │ sq_head  (kernel updates)   │◄──────│ kernel reads sq_head           │
  │ sq_tail  (user updates)     │──────►│ kernel advances sq_head        │
  │ sq_ring_mask                │       │                                │
  │ sq_ring_entries             │       │  io_uring_enter()              │
  └─────────────────────────────┘       │  - processes SQEs              │
                                        │  - posts CQEs                  │
  SQE Array (mmap IORING_OFF_SQES)      │                                │
  ┌──────┬──────┬──────┬──────┐         └────────────────────────────────┘
  │ sqe0 │ sqe1 │ sqe2 │ sqe3 │◄── user writes SQEs here
  └──────┴──────┴──────┴──────┘    SQ ring array[tail & mask] = sqe_index
  
  CQ Ring (mmap IORING_OFF_CQ_RING)
  ┌─────────────────────────────┐
  │ cq_head  (user updates)     │◄── user reads cqes, then advances cq_head
  │ cq_tail  (kernel updates)   │◄── kernel posts completions here
  │ cq_ring_mask                │
  │ cq_ring_entries             │
  │ CQE array[]                 │
  └─────────────────────────────┘
```

Three distinct memory regions, each mmap'd from the io_uring file descriptor:

| Region | mmap offset constant | Who writes |
|--------|---------------------|-----------|
| SQ ring (control) | `IORING_OFF_SQ_RING` (0) | User writes `sq_tail`; kernel writes `sq_head` |
| SQE array | `IORING_OFF_SQES` (0x10000000ULL) | User writes SQE contents |
| CQ ring (control + CQE array) | `IORING_OFF_CQ_RING` (0x8000000ULL) | Kernel writes `cq_tail`, CQEs; user writes `cq_head` |

---

## io_uring_sqe: Submission Queue Entry

Defined in `<linux/io_uring.h>`:

```c
struct io_uring_sqe {
    __u8    opcode;        // IORING_OP_READ, IORING_OP_WRITE, IORING_OP_ACCEPT, ...
    __u8    flags;         // IOSQE_IO_LINK, IOSQE_FIXED_FILE, IOSQE_IO_DRAIN, ...
    __u16   ioprio;        // I/O priority (0 = default)
    __s32   fd;            // file descriptor (or fixed file index if IOSQE_FIXED_FILE)
    union {
        __u64 off;         // file offset (read/write), or 0 for sockets
        __u64 addr2;       // secondary address (recvmsg, sendmsg)
        struct {
            __u32 cmd_op;
            __u32 __pad1;
        };
    };
    union {
        __u64 addr;        // buffer address (read/write) or iovec pointer
        __u64 splice_off_in;
    };
    __u32   len;           // buffer length or iovec count
    union {
        __kernel_rwf_t rw_flags;      // read/write flags (RWF_*)
        __u32          fsync_flags;
        __u16          poll_events;
        __u32          poll32_events;
        __u32          sync_range_flags;
        __u32          msg_flags;     // sendmsg/recvmsg flags
        __u32          timeout_flags;
        __u32          accept_flags;
        __u32          cancel_flags;
        __u32          open_flags;
        __u32          statx_flags;
        __u32          fadvise_advice;
        __u32          splice_flags;
        __u32          rename_flags;
        __u32          unlink_flags;
        __u32          hardlink_flags;
        __u32          xattr_flags;
        __u32          msg_ring_flags;
        __u32          uring_cmd_flags;
        __u32          waitid_flags;
        __u32          futex_flags;
        __u32          install_fd_flags;
        __u32          nop_flags;
    };
    __u64   user_data;     // opaque value echoed back in CQE — use it as a pointer or ID
    union {
        __u16 buf_index;   // index into registered buffer table (IOSQE_FIXED_FILE/buffer)
        __u16 buf_group;   // buffer group for provided buffers
    } __attribute__ ((__packed__));
    __u16   personality;   // credential ID (for privilege-escalation prevention)
    union {
        __s32 splice_fd_in;
        __u32 file_index;  // fixed file index when registering
        __u32 optlen;
        struct {
            __u16 addr_len;
            __u16 __pad3[1];
        };
    };
    union {
        struct { __u64 addr3; __u64 __pad2[1]; };
        __u8 cmd[0];       // variable-length inline cmd for IORING_OP_URING_CMD
    };
};
```

**Size:** 64 bytes. The SQE fits in one cache line on most architectures.

### Key fields explained

**`opcode`** — The operation type. Common values:

```text
IORING_OP_NOP          =  0   no-op (useful for draining, testing)
IORING_OP_READV        =  1   scatter read (iovec array in addr)
IORING_OP_WRITEV       =  2   gather write
IORING_OP_FSYNC        =  3   fsync
IORING_OP_READ_FIXED   =  4   read into registered buffer
IORING_OP_WRITE_FIXED  =  5   write from registered buffer
IORING_OP_POLL_ADD     =  6   add an fd to io_uring's internal poll table
IORING_OP_ACCEPT       = 13   accept a connection
IORING_OP_ASYNC_CANCEL = 14   cancel a pending SQE
IORING_OP_TIMEOUT      = 11   fire after n completions or time elapsed
IORING_OP_CONNECT      = 16   connect to address
IORING_OP_SEND         = 26   send data to socket
IORING_OP_RECV         = 27   receive data from socket
IORING_OP_SEND_ZC      = 48   zero-copy send (kernel 6.0+)
IORING_OP_READ         = 22   single-buffer read (simpler than READV)
IORING_OP_WRITE        = 23   single-buffer write
```

**`flags`** — Per-SQE modifiers:

```text
IOSQE_IO_DRAIN    (1<<0)  wait for all previous SQEs to complete before this one
IOSQE_IO_LINK     (1<<1)  this SQE's success triggers the next linked SQE
IOSQE_IO_HARDLINK (1<<2)  like LINK but continues even if this SQE fails
IOSQE_ASYNC       (1<<4)  force async even if could be synchronous
IOSQE_BUFFER_SELECT (1<<3) pick buffer from registered buffer group
IOSQE_FIXED_FILE  (1<<7)  fd field is an index into the fixed file table
```

**`user_data`** — The kernel echoes this verbatim into the CQE. Use it as a pointer to your request struct or as a request ID. The kernel never dereferences it.

---

## io_uring_cqe: Completion Queue Entry

```c
struct io_uring_cqe {
    __u64 user_data;   // echoed from SQE
    __s32 res;         // result: return value of the equivalent syscall, or -errno
    __u32 flags;       // IORING_CQE_F_MORE (multishot has more), IORING_CQE_F_BUFFER, ...
};
```

**Size:** 16 bytes. The CQ has 2× entries of the SQ by default (can overflow if kernel can't post fast enough — `IORING_FEAT_NODROP` prevents loss).

`res` semantics: same as the equivalent syscall. `IORING_OP_READ` with res=512 means 512 bytes read. res=-11 means `EAGAIN`. res=-32 means `EPIPE`.

---

## io_uring_setup() and Parameters

```c
#include <linux/io_uring.h>
#include <sys/syscall.h>

int io_uring_setup(unsigned entries, struct io_uring_params *params);
```

`entries`: the number of SQ entries. Must be a power of two. The CQ is 2× entries by default (overridden with `IORING_SETUP_CQSIZE`).

```c
struct io_uring_params {
    __u32 sq_entries;         // actual SQ size (rounded up to power of two)
    __u32 cq_entries;         // actual CQ size
    __u32 flags;              // IORING_SETUP_* flags
    __u32 sq_thread_cpu;      // CPU affinity for SQPOLL thread
    __u32 sq_thread_idle;     // SQPOLL idle timeout in ms before sleeping
    __u32 features;           // kernel capabilities (output)
    __u32 wq_fd;              // io_uring fd to share worker pool with
    __u32 resv[3];
    struct io_sqring_offsets sq_off;  // mmap offsets for SQ ring fields
    struct io_cqring_offsets cq_off;  // mmap offsets for CQ ring fields
};
```

### Setup flags

```text
IORING_SETUP_IOPOLL     — kernel polls for I/O completion (O_DIRECT files only)
                          reduces latency at cost of CPU for the kernel
IORING_SETUP_SQPOLL     — kernel spawns sq_thread that polls SQ without syscalls
                          userspace never calls io_uring_enter to submit
IORING_SETUP_SQ_AFF     — pin SQPOLL thread to sq_thread_cpu
IORING_SETUP_CQSIZE     — use cq_entries field for CQ size instead of 2×sq
IORING_SETUP_CLAMP      — clamp sq_entries/cq_entries to kernel maximums
IORING_SETUP_ATTACH_WQ  — share async worker pool with another io_uring (wq_fd)
IORING_SETUP_DEFER_TASKRUN — batch CQE processing to explicit drain calls
```

---

## Ring Buffer Submission Protocol

liburing makes this transparent, but understanding the raw protocol is essential for debugging:

```c
// Get next SQE slot
unsigned tail = *ring->sq.ktail;    // load with memory_order_relaxed
unsigned index = tail & ring->sq.ring_mask;
struct io_uring_sqe *sqe = &ring->sq.sqes[index];

// Fill the SQE
io_uring_prep_read(sqe, fd, buf, len, offset);
sqe->user_data = (uint64_t)my_request;

// Advance tail (makes SQE visible to kernel)
// MUST use store_release to prevent CPU reordering
atomic_store_explicit(ring->sq.ktail, tail + 1, memory_order_release);

// Submit (unless SQPOLL)
io_uring_enter(ring_fd, 1, 0, 0, NULL);
```

The memory ordering is critical: the store to `sq_tail` must be visible to the kernel after all SQE field writes. On x86 (TSO), regular stores suffice; on ARM/RISC-V, a release store is required.

---

## Completion Harvesting Protocol

```c
// Check for completions
unsigned head = *ring->cq.khead;    // load with memory_order_acquire
unsigned tail = *ring->cq.ktail;    // kernel updated this

while (head != tail) {
    unsigned index = head & ring->cq.ring_mask;
    struct io_uring_cqe *cqe = &ring->cq.cqes[index];
    
    // Process: cqe->user_data, cqe->res, cqe->flags
    process_completion(cqe);
    
    head++;
}
// Advance head: kernel can now reuse those CQE slots
atomic_store_explicit(ring->cq.khead, head, memory_order_release);
```

The CQ head store is a release to ensure the kernel sees updated head before writing new CQEs into the now-free slots.

---

## io_uring_probe: Supported Operations

Not all operations are available on every kernel. Use `io_uring_probe`:

```c
struct io_uring_probe *probe = io_uring_get_probe_ring(&ring);
for (int op = 0; op < probe->last_op; op++) {
    if (io_uring_opcode_supported(probe, op)) {
        printf("op %d supported\n", op);
    }
}
io_uring_free_probe(probe);
```

This is what the first challenge asks you to run.

---

## liburing: The Practical Abstraction

The raw syscall interface requires careful memory ordering and mmap offset math. liburing (Jens Axboe's companion library) wraps it:

```c
#include <liburing.h>

struct io_uring ring;
io_uring_queue_init(32, &ring, 0);    // 32 entries, no special flags

// Get SQE
struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
io_uring_prep_read(sqe, fd, buf, len, 0);
io_uring_sqe_set_data(sqe, my_ptr);   // sets user_data

// Submit
io_uring_submit(&ring);               // calls io_uring_enter

// Wait for one completion
struct io_uring_cqe *cqe;
io_uring_wait_cqe(&ring, &cqe);
int result = cqe->res;
io_uring_cqe_seen(&ring, cqe);        // advances cq_head
```

liburing is available as `liburing-dev` on Ubuntu. All challenges use it.

---

## io_uring vs. epoll: Mental Model Shift

```text
  epoll model (event-driven):
  ─────────────────────────────
  while (1) {
    n = epoll_wait(epfd, events, 128, -1);  // syscall: wait for readiness
    for each event:
      recv(fd, buf, len, 0);                // syscall: do the actual I/O
      send(fd, response, rlen, 0);          // syscall: send response
  }
  // 3 syscalls minimum per request

  io_uring model (completion-driven):
  ─────────────────────────────────────
  while (1) {
    // submit recv SQE (can batch many at once)
    sqe = io_uring_get_sqe(&ring);
    io_uring_prep_recv(sqe, fd, buf, len, 0);
    io_uring_submit(&ring);               // 1 syscall for N ops (or 0 with SQPOLL)
    
    // wait for completion
    io_uring_wait_cqe(&ring, &cqe);       // kernel already has the data
    // cqe->res == bytes received
    io_uring_cqe_seen(&ring, cqe);
  }
  // 1 syscall for N operations; 0 with SQPOLL
```

The completion model inverts control: instead of asking "which fds are ready so I can call recv?", you say "recv from this fd; tell me when it is done." The kernel handles the wait internally.

---

## Debugging io_uring Setup and Structure

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `io_uring_setup` fails with `ENOMEM` | Ring size too large; kernel cannot allocate contiguous memory | Reduce `entries` to a power of two <= 4096; free memory and retry |
| `io_uring_get_sqe` returns NULL | Submission ring is full — all slots are occupied and not yet consumed by the kernel | Call `io_uring_submit` to flush, or drain completions; ring full means no new SQEs until head advances |
| CQE `res` returns `-EINVAL` | SQE `opcode` or flags combination is invalid, or a required field is zero | Check the opcode against the kernel version with `io_uring_get_probe_ring`; verify all required SQE fields |
| `io_uring_wait_cqe` blocks forever | SQE was submitted but the operation will never complete (e.g., recv on a socket with no sender) | Add a `IORING_OP_TIMEOUT` SQE linked to the recv; set a reasonable timeout |
| Completions arrive with `res=-ECANCELED` | A linked SQE chain's preceding operation failed, so subsequent SQEs were cancelled | Check the res of the first SQE in the chain; handle the original error before the cancellation |
| `mmap` for `IORING_OFF_SQES` fails | Ring fd closed before mmap, or wrong offset constant used | Ensure ring fd is open; use the correct offsets: SQ ring=0, SQEs=0x10000000ULL, CQ ring=0x8000000ULL |
| CQ overflow: completions are dropped | Userspace not draining CQEs fast enough — CQ ring is full | Increase CQ size with `IORING_SETUP_CQSIZE`; drain CQEs in a tighter loop; monitor `IORING_SQ_CQ_OVERFLOW` flag |

### Diagnose each

```bash
# Check which io_uring operations are supported on the running kernel
cat > probe.c << 'EOF'
#include <liburing.h>
#include <stdio.h>
int main() {
    struct io_uring ring;
    io_uring_queue_init(1, &ring, 0);
    struct io_uring_probe *p = io_uring_get_probe_ring(&ring);
    for (int i = 0; i <= p->last_op; i++)
        if (io_uring_opcode_supported(p, i)) printf("op %d supported\n", i);
    io_uring_queue_exit(&ring);
}
EOF
gcc probe.c -o probe -luring && ./probe

# Monitor io_uring events with BPF (production-safe)
bpftrace -e 'tracepoint:io_uring:io_uring_submit_sqe { @[comm] = count(); }'
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name the three mmap regions of an io_uring instance and state which side (user or kernel) owns the head and tail pointer of each.
2. Explain the purpose of `user_data` in an SQE — what does the kernel do with it, and how is it used in practice?
3. Describe the size of an SQE and a CQE in bytes and explain why fitting the SQE in one cache line matters for performance.
4. Walk through the three steps of submitting a single SQE: writing the SQE fields, advancing the tail, and notifying the kernel.
5. What does `res` in a CQE represent — give an example of a successful value and two error values for a recv operation.
6. Explain the difference between `IORING_SETUP_IOPOLL` and `IORING_SETUP_SQPOLL` — what does each require, and what does each eliminate?
7. What happens when the CQ ring fills up — what is the difference between default behavior and `IORING_FEAT_NODROP`?
8. How do you determine at runtime which io_uring opcodes the running kernel supports, without hardcoding kernel version checks?

➡ Next: Module 03 — Submission & Completion Rings: Protocol Deep Dive
