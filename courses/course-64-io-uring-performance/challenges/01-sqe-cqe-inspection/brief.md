# Challenge 01 — SQE/CQE Inspection: Probing Supported Operations

## Situation

You are onboarding a new service onto a Linux 5.15 host. The service uses io_uring for all I/O. Before writing a single line of io_uring code, you need to know which operations (`IORING_OP_*`) the kernel supports.

The io_uring subsystem ships a probe mechanism: `io_uring_register(IORING_REGISTER_PROBE)`. It returns a bitmap of every supported opcode. `liburing` wraps this as `io_uring_get_probe_ring()`.

Your task is to write a small C program that:
1. Initialises an io_uring instance
2. Calls `io_uring_get_probe_ring()` to fetch the probe
3. Iterates every opcode from 0 to `probe->last_op`
4. Prints one line per supported opcode: `SUPPORTED: <opcode_number>`
5. Saves the full output to `~/.kube-dojo-work/io-uring-performance/01-sqe-cqe-inspection/probe.txt`
6. Verifies that `IORING_OP_READ` (opcode 22) is listed as supported

---

## Environment

A privileged Docker container named `dojo-uring-probe` is running. It has `liburing-dev`, `gcc`, and `make` installed.

Enter the container:

```bash
docker exec -it dojo-uring-probe bash
```

The scaffold is at `/workspace/`:

```bash
ls /workspace/
# main.c   Makefile
```

---

## Your Task

1. Enter the container: `docker exec -it dojo-uring-probe bash`
2. Open `/workspace/main.c` and fill in the `TODO` section
3. Run `make` to compile
4. Run `./probe > /output/probe.txt`
5. Verify `IORING_OP_READ` appears as `SUPPORTED: 22` in `/output/probe.txt`

The `/output/` directory inside the container is bind-mounted to `~/.kube-dojo-work/io-uring-performance/01-sqe-cqe-inspection/`.

---

## Background: io_uring_probe Structure

```c
struct io_uring_probe_op {
    __u8  op;
    __u8  resv;
    __u16 flags;   // IO_URING_OP_SUPPORTED (1<<0) if supported
    __u32 resv2;
};

struct io_uring_probe {
    __u8 last_op;    // highest op code the kernel knows about
    __u8 ops_len;    // entries in ops[] that are valid
    __u16 resv;
    __u32 resv2[3];
    struct io_uring_probe_op ops[0];
};
```

`io_uring_opcode_supported(probe, op)` returns true if `ops[op].flags & IO_URING_OP_SUPPORTED`.

---

## Key Constants

```text
IORING_OP_NOP     =  0
IORING_OP_READV   =  1
IORING_OP_WRITEV  =  2
IORING_OP_READ    = 22   <- must be SUPPORTED
IORING_OP_WRITE   = 23
IORING_OP_ACCEPT  = 13
IORING_OP_RECV    = 26
IORING_OP_SEND    = 27
```

---

## Verifying

Run the verifier from the host:

```bash
bash courses/course-64-io-uring-performance/challenges/01-sqe-cqe-inspection/verify.sh
```
