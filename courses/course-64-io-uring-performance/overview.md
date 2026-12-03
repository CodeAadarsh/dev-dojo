# io_uring & High-Performance I/O — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20-28 h  
> **Prerequisites:** course-44-linux-kernel, C programming, Linux system calls, basic networking  
> **Topics:** linux, io-uring, performance, systems, networking

---

## About This Course

io_uring is the fastest I/O interface Linux has ever shipped: a shared-memory ring between userspace and kernel that eliminates syscall overhead, enables zero-copy sends, and powers the thread-per-core runtimes behind the highest-throughput servers on the planet. This course dissects every layer — SQ/CQ ring layout, SQE/CQE structures, fixed buffer and file registration, SQPOLL kernel threads, multishot accept, zero-copy TCP send — then benchmarks io_uring against epoll and builds toward production patterns in Rust (Glommio, tokio-uring) and C (liburing), with eight challenges that implement, measure, and stress each mechanism inside a privileged Linux container.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Linux I/O Models: From Blocking to io_uring

In 2018, Cloudflare's HTTP/3 proxy was spending 35% of CPU time inside the kernel just transitioning between `epoll_wait`, `recvmsg`, and `sendmsg`. Each connection required two or three syscalls per packet exchange. At 1M active connections, `strace -c` showed the process executing 400K syscalls per second — not because the network was slow, but because the I/O API itself was the bottleneck. This module traces the full history from blocking reads to io_uring, explaining the specific problem each generation solved and what it left unsolved.

### Module 02: io_uring Architecture: Rings, Structures, and Setup

The io_uring paper by Jens Axboe opens with a constraint: on a modern NVMe SSD at 10M IOPS, a 1µs syscall overhead per operation consumes the entire I/O budget in syscall overhead alone. The ring design exists to make the common path — submitting work, collecting completions — a pure memory operation. This module walks the data structures in detail.

### Module 03: Submission & Completion Rings: Protocol Deep Dive

Understanding the ring protocol at the memory level explains why io_uring is fast and what goes wrong when it is misused. This module covers the mmap layout, the submission flow, SQE flags, and the two completion strategies: polling (IOPOLL) and waiting (io_uring_enter with IORING_ENTER_GETEVENTS).

### Module 04: Fixed Buffers & Registered Files: Eliminating Per-Call Overhead

Every `read()` or `recv()` syscall in a standard io_uring setup requires the kernel to: 1. Translate the userspace buffer address into kernel page structures (`get_user_pages`) 2. Pin those pages in physical memory (prevent page reclaim during DMA) 3. After the I/O, unpin them

### Module 05: io_uring Networking: Accept, Recv, Send, and Zero-Copy

The standard epoll-based TCP server calls `accept()`, `recv()`, and `send()` as separate syscalls. At 100K connections/second, the accept loop alone is 100K syscalls per second. io_uring replaces all three with SQE submissions, and multishot accept eliminates re-arming entirely. This module builds toward a complete io_uring HTTP server.

### Module 06: io_uring vs epoll Benchmarking: Methodology and SQPOLL

Benchmarking I/O subsystems is easy to do wrong. This module covers the correct methodology: controlling for CPU, measuring syscall overhead with strace, using wrk and fio correctly, reading latency percentiles, and understanding when SQPOLL achieves truly zero-syscall submission.

### Module 07: Production io_uring: Tokio, Glommio, liburing, Security

io_uring reached production-grade stability around kernel 5.15 (the Ubuntu 22.04 LTS kernel). The ecosystem has since matured: Rust's Glommio and tokio-uring offer safe async wrappers, liburing is the standard C library, and container security teams have documented the threat model and mitigations.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | SQE/CQE Inspection: Probing Supported Operations | Hard | verifier | 25 min | 50 pts |
| 2 | Fixed Buffer Read | Hard | verifier | 40 min | 75 pts |
| 3 | Linked SQE Chain: Read → Write Without Syscalls | Insane | verifier | 60 min | 100 pts |
| 4 | SQPOLL: Syscall-Free I/O Submission | Hard | verifier | 45 min | 75 pts |
| 5 | Multishot Accept: One SQE, Many Connections | Insane | verifier | 60 min | 100 pts |
| 6 | io_uring vs epoll Benchmark | Hard | verifier | 50 min | 75 pts |
| 7 | Glommio: Thread-per-Core HTTP Server | Hard | verifier | 50 min | 75 pts |
| 8 | Zero-Copy Send: IORING_OP_SEND_ZC | Insane | verifier | 70 min | 125 pts |

### Challenge Objectives

**1. SQE/CQE Inspection: Probing Supported Operations:** Use io_uring_probe to list all opcodes supported on the running kernel, verify that IORING_OP_READ is available, and save the probe output to a file that the verifier checks.
**2. Fixed Buffer Read:** Implement a fixed-buffer read using IORING_OP_READ_FIXED and io_uring_register_buffers. The program reads a test file into a registered buffer and prints its contents; the verifier compiles and runs it.
**3. Linked SQE Chain: Read → Write Without Syscalls:** Implement a linked SQE chain that reads from one file and writes to another using IOSQE_IO_LINK, submitting both operations in a single io_uring_submit call. The verifier checks that the output file contains the expected content.
**4. SQPOLL: Syscall-Free I/O Submission:** Configure io_uring with IORING_SETUP_SQPOLL inside a privileged Docker container, run a read loop, and verify via strace that io_uring_enter is called 0 times for submission — only for CQE waiting.
**5. Multishot Accept: One SQE, Many Connections:** Implement an HTTP server using IORING_OP_ACCEPT with the IORING_ACCEPT_MULTISHOT flag. The server must accept and respond to 5 sequential connections without re-submitting the accept SQE between them. The verifier tests this with curl.
**6. io_uring vs epoll Benchmark:** Run the two provided echo servers (epoll and io_uring) under wrk, record throughput for each, and write results to result.json. The verifier checks that result.json exists, has valid throughput values, and io_uring throughput >= epoll throughput.
**7. Glommio: Thread-per-Core HTTP Server:** Implement a thread-per-core HTTP server using Glommio's LocalExecutorBuilder. The server binds on port 9083 with SO_REUSEPORT, spawns one executor per CPU, and passes an integration test that sends 10 sequential requests.
**8. Zero-Copy Send: IORING_OP_SEND_ZC:** Implement IORING_OP_SEND_ZC (zero-copy TCP send) inside a privileged Docker container. The program sends a 1MB buffer via zero-copy, waits for both the send CQE and the notification CQE (IORING_CQE_F_NOTIF), then prints ZC_OK. The verifier skips gracefully if kernel < 6.0 and fails if the program errors on a 6.0+ kernel.

---

## Suggested Learning Order

```
Module 1: Linux I/O Models: From Blocking to io_uring
  ↓
Module 2: io_uring Architecture: Rings, Structures, and Setup
  ↓
Module 3: Submission & Completion Rings: Protocol Deep Dive
  ↓
Module 4: Fixed Buffers & Registered Files: Eliminating Per-Call Overhead
  ↓
Module 5: io_uring Networking: Accept, Recv, Send, and Zero-Copy
  ↓
Module 6: io_uring vs epoll Benchmarking: Methodology and SQPOLL
  ↓
Module 7: Production io_uring: Tokio, Glommio, liburing, Security
  ↓
Challenge 1: SQE/CQE Inspection: Probing Supported Operations
  ↓
Challenge 2: Fixed Buffer Read
  ↓
Challenge 3: Linked SQE Chain: Read → Write Without Syscalls
  ↓
Challenge 4: SQPOLL: Syscall-Free I/O Submission
  ↓
Challenge 5: Multishot Accept: One SQE, Many Connections
  ↓
Challenge 6: io_uring vs epoll Benchmark
  ↓
Challenge 7: Glommio: Thread-per-Core HTTP Server
  ↓
Challenge 8: Zero-Copy Send: IORING_OP_SEND_ZC
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
