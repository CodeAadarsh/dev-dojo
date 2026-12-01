# Challenge 07 — Glommio: Thread-per-Core HTTP Server

## Background

Glommio is a Rust async runtime built entirely on io_uring, using the **thread-per-core** model: each executor runs on exactly one CPU core and processes all its connections without ever acquiring a lock or sharing data with other cores. `SO_REUSEPORT` distributes incoming TCP connections across cores at the kernel level.

This model eliminates:
- Cross-thread data sharing (no `Arc<Mutex<_>>`)
- Work-stealing overhead (no cross-CPU cache invalidation)
- Thread context switching (each core has one executor, one `io_uring` instance)

---

## Your Task

The scaffold at `~/.kube-dojo-work/io-uring-performance/07-glommio-thread-per-core/` is a Rust project with:
- `src/main.rs` — partial implementation with TODO sections
- `src/lib.rs` — empty (place helper code here if needed)
- `Cargo.toml` — Glommio dependency included
- `tests/integration_test.rs` — integration test that starts the server and sends 10 requests

Fill in the TODO sections in `src/main.rs` to implement the server. Then run:

```bash
cargo test 2>&1 | tail -20
```

The integration test passes when all 10 requests return "OK".

---

## Setup

```bash
bash courses/course-64-io-uring-performance/challenges/07-glommio-thread-per-core/setup.sh
cd ~/.kube-dojo-work/io-uring-performance/07-glommio-thread-per-core/
# Edit src/main.rs
cargo test
```

---

## Note on Glommio and macOS

Glommio requires Linux with io_uring. On macOS, the test must run inside a Linux container:

```bash
# macOS: use the Docker container provided by setup.sh
docker exec -it dojo-uring-glommio bash
cd /workspace
# Edit src/main.rs
cargo test
```

---

## Verifying

```bash
bash courses/course-64-io-uring-performance/challenges/07-glommio-thread-per-core/verify.sh
```
