# Submission & Completion Rings: Protocol Deep Dive

Understanding the ring protocol at the memory level explains why io_uring is fast and what goes wrong when it is misused. This module covers the mmap layout, the submission flow, SQE flags, and the two completion strategies: polling (IOPOLL) and waiting (io_uring_enter with IORING_ENTER_GETEVENTS).

---

## mmap Layout After io_uring_setup()

After `io_uring_setup()` succeeds, the returned fd supports three mmap regions:

```c
int ring_fd = io_uring_setup(QUEUE_DEPTH, &params);

// Map the SQ ring control structure
void *sq_ring = mmap(NULL,
    params.sq_off.array + params.sq_entries * sizeof(unsigned),
    PROT_READ | PROT_WRITE, MAP_SHARED | MAP_POPULATE,
    ring_fd, IORING_OFF_SQ_RING);  // offset 0

// Map the SQE array (separate from SQ ring)
struct io_uring_sqe *sqes = mmap(NULL,
    params.sq_entries * sizeof(struct io_uring_sqe),
    PROT_READ | PROT_WRITE, MAP_SHARED | MAP_POPULATE,
    ring_fd, IORING_OFF_SQES);     // offset 0x10000000ULL

// Map the CQ ring (includes CQE array at cq_off.cqes offset within this map)
void *cq_ring = mmap(NULL,
    params.cq_off.cqes + params.cq_entries * sizeof(struct io_uring_cqe),
    PROT_READ | PROT_WRITE, MAP_SHARED | MAP_POPULATE,
    ring_fd, IORING_OFF_CQ_RING);  // offset 0x8000000ULL
```

Extracting pointers from the mapped regions:

```c
// SQ ring pointers
unsigned *sq_head   = sq_ring + params.sq_off.head;
unsigned *sq_tail   = sq_ring + params.sq_off.tail;
unsigned *sq_mask   = sq_ring + params.sq_off.ring_mask;
unsigned *sq_array  = sq_ring + params.sq_off.array;  // indirection array

// CQ ring pointers
unsigned *cq_head   = cq_ring + params.cq_off.head;
unsigned *cq_tail   = cq_ring + params.cq_off.tail;
unsigned *cq_mask   = cq_ring + params.cq_off.ring_mask;
struct io_uring_cqe *cqes = cq_ring + params.cq_off.cqes;
```

### Why the indirection array?

The SQ ring has an `array[]` of `unsigned` indices that point into `sqes[]`. This allows out-of-order SQE preparation: you can write SQEs in slots 0, 1, 2 of the SQE array, then submit them in any order by putting {2, 0, 1} in the SQ array. liburing always uses sequential indexing (index == position), but the design supports future reuse.

---

## Submitting SQEs: The Complete Flow

```text
Step 1: Check ring space
─────────────────────────────────
  head = load_acquire(sq_head)
  tail = load_relaxed(sq_tail)
  if (tail - head >= ring_entries): ring full, wait for kernel to advance head

Step 2: Write SQE
─────────────────────────────────
  slot = tail & ring_mask
  sqes[slot].opcode = IORING_OP_READ
  sqes[slot].fd     = fd
  sqes[slot].addr   = (uint64_t)buf
  sqes[slot].len    = len
  sqes[slot].off    = offset
  sqes[slot].user_data = request_id
  sq_array[slot] = slot   // indirection: slot n → sqe n

Step 3: Advance tail (atomic release)
─────────────────────────────────
  store_release(sq_tail, tail + 1)
  // The release fence ensures sqe field writes are visible before tail increment

Step 4: Notify kernel (optional)
─────────────────────────────────
  io_uring_enter(ring_fd, 1, 0, IORING_ENTER_SQ_WAKEUP, NULL)
  // With SQPOLL: kernel sq_thread sees tail change without syscall
  // Without SQPOLL: io_uring_enter is required; pass submit_count in arg2
```

---

## SQE Flags: Per-Operation Modifiers

### IOSQE_IO_LINK: Dependent Operation Chain

```text
SQE0 (IORING_OP_READ, IOSQE_IO_LINK)
  │  success → 
SQE1 (IORING_OP_WRITE, IOSQE_IO_LINK)
  │  success → 
SQE2 (IORING_OP_FSYNC)
  │  if SQE0 fails: SQE1 and SQE2 are cancelled with res=-ECANCELED
```

LINK creates a chain: each SQE in the chain waits for the previous one to complete successfully. If any SQE in the chain fails (res < 0), all subsequent linked SQEs are cancelled. The chain ends at the first SQE without IOSQE_IO_LINK.

Use case: read file → transform in-place → write result → fsync, all as a single atomic-looking sequence without returning to userspace between steps.

```c
struct io_uring_sqe *sqe;

// Step 1: read
sqe = io_uring_get_sqe(&ring);
io_uring_prep_read(sqe, in_fd, buf, len, 0);
io_uring_sqe_set_flags(sqe, IOSQE_IO_LINK);
io_uring_sqe_set_data(sqe, (void *)1);

// Step 2: write (linked from step 1)
sqe = io_uring_get_sqe(&ring);
io_uring_prep_write(sqe, out_fd, buf, len, 0);
io_uring_sqe_set_flags(sqe, IOSQE_IO_LINK);
io_uring_sqe_set_data(sqe, (void *)2);

// Step 3: fsync (linked from step 2, no LINK flag = end of chain)
sqe = io_uring_get_sqe(&ring);
io_uring_prep_fsync(sqe, out_fd, IORING_FSYNC_DATASYNC);
io_uring_sqe_set_data(sqe, (void *)3);

io_uring_submit(&ring);
// Three SQEs submitted in one syscall; kernel executes them sequentially
```

### IOSQE_IO_HARDLINK

Same as IOSQE_IO_LINK, but the chain continues even if the preceding SQE fails. The failed SQE's -errno is still reported in its CQE, but the next SQE executes regardless.

### IOSQE_IO_DRAIN

This SQE will not start until all previously submitted SQEs have completed. Acts as a barrier. Use for correctness: "do not start this cleanup until all prior I/O is done."

```c
sqe = io_uring_get_sqe(&ring);
io_uring_prep_fsync(sqe, fd, 0);
io_uring_sqe_set_flags(sqe, IOSQE_IO_DRAIN);
// All previously submitted SQEs complete before this fsync runs
```

### IOSQE_FIXED_FILE

The `fd` field is not a file descriptor but an index into the registered file table. Saves the kernel from doing `fdget()` (which takes the file's reference count lock) on every operation.

```c
// Register files once
int fds[4] = {sock0, sock1, sock2, sock3};
io_uring_register_files(&ring, fds, 4);

// Now use index 0 instead of sock0
sqe = io_uring_get_sqe(&ring);
io_uring_prep_recv(sqe, 0, buf, len, 0);  // fd=0 means fds[0]=sock0
io_uring_sqe_set_flags(sqe, IOSQE_FIXED_FILE);
```

### IOSQE_ASYNC

Force the kernel to run the operation asynchronously even if it could complete synchronously (e.g., data already in page cache). Useful when you want consistent async behaviour for benchmarking or fairness.

---

## Completion Strategies

### Strategy 1: io_uring_enter with IORING_ENTER_GETEVENTS (Wait)

```c
// Submit + wait for at least 1 completion in one syscall
int ret = io_uring_enter(ring_fd,
    submit_count,          // SQEs to submit
    1,                     // min_complete: wait for at least 1 CQE
    IORING_ENTER_GETEVENTS,
    NULL);
// Returns when min_complete CQEs are available
// Combined submit+wait: common pattern for latency-sensitive code
```

This is the most common pattern. `io_uring_wait_cqe()` in liburing calls this.

### Strategy 2: io_uring_peek_cqe (Non-blocking Poll)

```c
struct io_uring_cqe *cqe;
int ret = io_uring_peek_cqe(&ring, &cqe);
if (ret == 0) {
    // cqe is ready
    process(cqe);
    io_uring_cqe_seen(&ring, cqe);
} else {
    // ret == -EAGAIN: nothing ready yet
}
```

Returns immediately. Suitable when you have other work to do while waiting for I/O.

### Strategy 3: IORING_SETUP_IOPOLL (Kernel I/O Polling)

```text
Flags: IORING_SETUP_IOPOLL
Requires: O_DIRECT file I/O (not sockets, not buffered files)
```

The kernel busy-polls the storage device (via `blk_poll`) instead of using interrupt-driven completion. Reduces latency to ~2µs for NVMe SSDs at the cost of a CPU core polling. Used by io_uring in high-frequency storage workloads (databases, log writers).

```c
struct io_uring_params params = {
    .flags = IORING_SETUP_IOPOLL,
};
int ring_fd = io_uring_setup(32, &params);

// Now io_uring_enter checks CQ directly without sleeping
io_uring_enter(ring_fd, 1, 1, IORING_ENTER_GETEVENTS | IORING_ENTER_IOPOLL, NULL);
```

### Strategy 4: IORING_SETUP_SQPOLL (Kernel SQ Polling)

The kernel spawns a kernel thread (`io_sq_thread`) that polls the SQ ring head/tail. When userspace advances `sq_tail`, the kernel thread sees it without a syscall.

```text
Userspace:                       Kernel sq_thread:
─────────────────────           ─────────────────────
write SQEs                      while (sq_thread_idle) {
advance sq_tail                     if (*sq_tail != *sq_head) {
(no io_uring_enter!)                    process_sqes();
                                    }
                                    cpu_relax();
                                }
                                // After sq_thread_idle ms of inactivity: sleep
                                // Userspace must set IORING_ENTER_SQ_WAKEUP to wake it
```

SQPOLL is the only mechanism that achieves truly zero-syscall I/O submission. The kernel thread runs on a dedicated CPU (set `sq_thread_cpu` in params) to avoid cache thrash.

---

## CQ Overflow Handling

If the CQ fills up (e.g., kernel posting completions faster than userspace drains), the kernel either:
1. Drops completions and sets `IORING_SQ_CQ_OVERFLOW` flag in the SQ ring's flags field (default behavior)
2. Never drops with `IORING_FEAT_NODROP` (kernel 5.5+): kernel buffers CQEs in an overflow list and flushes them when the CQ has space

```c
// Check for overflow
unsigned flags = atomic_load(sq_ring_flags);
if (flags & IORING_SQ_CQ_OVERFLOW) {
    // CQ was full; some CQEs may have been dropped (or held in overflow list)
    // Drain CQ more aggressively
}
```

liburing exposes `io_uring_cq_has_overflow()` for this check. In production code, always drain the CQ faster than you submit new SQEs, or size the CQ larger with `IORING_SETUP_CQSIZE`.

---

## Submission Batching: Amortizing Syscall Cost

The key throughput technique: submit many SQEs in one `io_uring_enter` call.

```c
// Prepare 64 reads
for (int i = 0; i < 64; i++) {
    struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
    io_uring_prep_read(sqe, fds[i], bufs[i], BUF_SIZE, 0);
    io_uring_sqe_set_data(sqe, &requests[i]);
}

// Submit all 64 in one syscall
io_uring_submit(&ring);  // internally: io_uring_enter(ring_fd, 64, 0, 0, NULL)
```

vs. the epoll pattern which requires 64 individual `read()` syscalls.

---

## Measuring Ring Utilization

```bash
# With perf, count io_uring_enter calls per second
perf stat -e syscalls:sys_enter_io_uring_enter -p <pid> sleep 5

# With strace (high overhead, dev/test only)
strace -c -e io_uring_enter ./myapp

# With BPF (production-safe)
bpftrace -e 'tracepoint:syscalls:sys_enter_io_uring_enter { @[comm] = count(); }'
```

A well-tuned io_uring application should show 1–10 `io_uring_enter` calls per second (from periodic waits), not thousands. If you see hundreds per second, you are not batching effectively.

---

## Debugging Ring Protocol Issues

Memory ordering and ring flow bugs are intermittent on strongly-ordered CPUs (x86) but consistent on weakly-ordered ones (ARM).

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Operations complete out of expected order | Missing `IOSQE_IO_LINK` flag between dependent SQEs | Add `IOSQE_IO_LINK` to all but the last SQE in a dependent chain |
| Linked chain SQE returns `-ECANCELED` with no apparent error | The first SQE in the chain returned a non-zero error | Check every CQE `res` in the chain; a negative res on any linked SQE cancels all subsequent ones |
| Writes to SQE fields appear to be ignored | `store_release` to `sq_tail` issued before SQE fields were written (CPU reorder on ARM) | Ensure all SQE fields are written before the atomic `store_release`; use liburing to avoid this |
| `io_uring_get_sqe` returns NULL but ring should have space | CQ overflow stalls SQ processing — kernel cannot post CQEs so it stops consuming SQEs | Drain CQEs more aggressively; check `io_uring_cq_has_overflow()` before each submit |
| SQPOLL: operations submitted but never complete | `io_sq_thread` went to sleep after `sq_thread_idle` ms | Check `IORING_SQ_NEED_WAKEUP` before advancing tail; call `io_uring_enter` with `IORING_ENTER_SQ_WAKEUP` |
| `IOSQE_IO_DRAIN` causes all subsequent ops to stall | Drain SQE is waiting for all prior ops, some of which are waiting on slow I/O | Use `IOSQE_IO_LINK` for sequential dependencies instead of `DRAIN`; reserve drain for barrier semantics only |
| Non-zero `cqe->res` for `IORING_OP_NOP` | The NOP was linked and a prior SQE in the chain failed; NOP was cancelled with `-ECANCELED` | Check all CQEs in the chain in order; `-ECANCELED` on a NOP means the chain was broken earlier |

### Diagnose each

```bash
# Trace io_uring SQE submissions and completions
bpftrace -e '
  tracepoint:io_uring:io_uring_submit_sqe { printf("submit op=%d\n", args->op); }
  tracepoint:io_uring:io_uring_complete    { printf("complete res=%d\n", args->res); }
'

# Count io_uring_enter calls per second (measure batching efficiency)
perf stat -e syscalls:sys_enter_io_uring_enter -p <pid> sleep 5

# Check for CQ overflow events
bpftrace -e 'tracepoint:io_uring:io_uring_cqring_wait { @cq_waits = count(); }'
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the two-step SQE indirection: what is `sq_array[]` for, and what index mapping does liburing use by default?
2. Walk through the memory ordering requirement when advancing `sq_tail` on ARM versus x86 — what instruction type is needed and why?
3. Describe `IOSQE_IO_LINK` semantics: if SQE0 → SQE1 → SQE2 are chained and SQE1 returns `-EIO`, what happens to SQE2?
4. Explain `IOSQE_IO_DRAIN` and state a scenario where it is the correct tool and a scenario where `IOSQE_IO_LINK` is the better choice.
5. What is the SQPOLL idle mechanism — when does `io_sq_thread` sleep, what flag signals this to userspace, and what must userspace do to wake it?
6. Describe the two completion harvesting strategies (wait vs peek) and state when you would choose each.
7. What is CQ overflow, what causes it, and how does `IORING_FEAT_NODROP` change the behavior?
8. How many `io_uring_enter` calls per second should a well-tuned io_uring application make, and what does a high count indicate?

➡ Next: Module 04 — Fixed Buffers & Registered Files: Eliminating Per-Call Overhead
