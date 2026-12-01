# Challenge 03 — Linked SQE Chain: Read → Write

## Background

A linked SQE chain lets you express dependent I/O operations without returning to userspace between them. Setting `IOSQE_IO_LINK` on a SQE means: "do not start the next SQE until this one completes. If I fail, cancel the rest of the chain."

This is the io_uring equivalent of "read file A, write contents to file B" — without two separate `io_uring_enter()` calls or any synchronisation code between them.

---

## Your Task

The scaffold at `~/.kube-dojo-work/io-uring-performance/03-linked-sqe-chain/` contains:
- `main.c` — partial implementation with TODO sections
- `Makefile`
- `input.txt` — source file

Implement the linked chain:
1. Submit SQE #1: `IORING_OP_READ` from `input.txt` into buffer, with `IOSQE_IO_LINK`
2. Submit SQE #2: `IORING_OP_WRITE` from same buffer to `output.txt` (no LINK flag — end of chain)
3. Call `io_uring_submit()` **once** for both SQEs
4. Wait for **both** CQEs
5. Print `CHAIN_OK` to stdout if both CQEs have `res >= 0`

---

## Expected Output

```
CHAIN_OK: read=<N> write=<N>
```

The verifier checks:
- `output.txt` exists and has the same content as `input.txt`
- Program output contains `CHAIN_OK`

---

## Setup

```bash
bash courses/course-64-io-uring-performance/challenges/03-linked-sqe-chain/setup.sh
cd ~/.kube-dojo-work/io-uring-performance/03-linked-sqe-chain/
# Edit main.c
make
./solution
```

---

## Key Points

- `IOSQE_IO_LINK` goes in `sqe->flags` or via `io_uring_sqe_set_flags(sqe, IOSQE_IO_LINK)`
- The chain ends at the first SQE **without** `IOSQE_IO_LINK`
- Both SQEs must be prepared before `io_uring_submit()` is called
- Two CQEs will arrive: one per SQE. Wait for both with two `io_uring_wait_cqe()` calls
- If the read CQE `res < 0`, the write CQE will have `res == -ECANCELED`
