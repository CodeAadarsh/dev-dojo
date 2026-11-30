# Challenge 02 — Fixed Buffer Read

## Background

A standard `read()` or `IORING_OP_READ` requires the kernel to pin the userspace buffer pages on every call (`get_user_pages`). For high-frequency I/O, this is measurable overhead.

**Fixed buffers** eliminate it: register a buffer once with `io_uring_register_buffers()` — the kernel pins the pages at registration. Subsequent reads use `IORING_OP_READ_FIXED`, which skips `get_user_pages` entirely.

---

## Your Task

The scaffold at `~/.kube-dojo-work/io-uring-performance/02-fixed-buffer-read/` contains:
- `main.c` — partial implementation with four TODO sections
- `Makefile` — compiles with `-luring`

Fill in the TODOs so the program:
1. Allocates a 64KB page-aligned buffer
2. Registers it with `io_uring_register_buffers()`
3. Opens the file passed as `argv[1]`
4. Submits an `IORING_OP_READ_FIXED` SQE (using `io_uring_prep_read_fixed`)
5. Waits for the CQE, prints the bytes read to stdout
6. Writes the buffer contents (null-terminated) to stdout

**Expected invocation:**

```bash
./solution test.txt
```

**Expected output includes the line:**

```
READ_FIXED: <N> bytes
```

where N is the number of bytes in test.txt.

---

## Setup

```bash
bash courses/course-64-io-uring-performance/challenges/02-fixed-buffer-read/setup.sh
```

This creates the scaffold in `~/.kube-dojo-work/io-uring-performance/02-fixed-buffer-read/`.

Build and test:

```bash
cd ~/.kube-dojo-work/io-uring-performance/02-fixed-buffer-read/
make
./solution test.txt
```

---

## Verifying

```bash
bash courses/course-64-io-uring-performance/challenges/02-fixed-buffer-read/verify.sh
```
