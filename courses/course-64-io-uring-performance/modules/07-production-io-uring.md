# Production io_uring: Tokio, Glommio, liburing, Security

io_uring reached production-grade stability around kernel 5.15 (the Ubuntu 22.04 LTS kernel). The ecosystem has since matured: Rust's Glommio and tokio-uring offer safe async wrappers, liburing is the standard C library, and container security teams have documented the threat model and mitigations.

---

## liburing: The Standard C Library

liburing is Jens Axboe's official userspace companion to io_uring. It wraps the raw mmap/syscall protocol.

```bash
# Install
apt-get install liburing-dev liburing2

# Compile
gcc -o server server.c -luring

# Version check
pkg-config --modversion liburing
```

### Key liburing functions

```c
// Setup / teardown
int  io_uring_queue_init(unsigned entries, struct io_uring *ring, unsigned flags);
int  io_uring_queue_init_params(unsigned entries, struct io_uring *ring,
                                struct io_uring_params *p);
void io_uring_queue_exit(struct io_uring *ring);

// SQE acquisition
struct io_uring_sqe *io_uring_get_sqe(struct io_uring *ring);

// Prep functions (one per opcode)
void io_uring_prep_read(struct io_uring_sqe *, int fd, void *buf, unsigned len, __u64 off);
void io_uring_prep_write(struct io_uring_sqe *, int fd, const void *buf, unsigned len, __u64 off);
void io_uring_prep_read_fixed(struct io_uring_sqe *, int fd, void *buf, unsigned len,
                              __u64 off, int buf_index);
void io_uring_prep_recv(struct io_uring_sqe *, int sockfd, void *buf, size_t len, int flags);
void io_uring_prep_send(struct io_uring_sqe *, int sockfd, const void *buf, size_t len, int flags);
void io_uring_prep_accept(struct io_uring_sqe *, int fd, struct sockaddr *, socklen_t *, int flags);
void io_uring_prep_multishot_accept(struct io_uring_sqe *, int fd, struct sockaddr *,
                                    socklen_t *, int flags);
void io_uring_prep_close(struct io_uring_sqe *, int fd);
void io_uring_prep_send_zc(struct io_uring_sqe *, int sockfd, const void *buf, size_t len,
                           int flags, unsigned zc_flags);

// user_data helpers
void io_uring_sqe_set_data(struct io_uring_sqe *, void *data);
void *io_uring_cqe_get_data(struct io_uring_cqe *);

// Submit
int  io_uring_submit(struct io_uring *ring);
int  io_uring_submit_and_wait(struct io_uring *ring, unsigned wait_nr);
int  io_uring_submit_and_wait_timeout(struct io_uring *ring, struct io_uring_cqe **cqe_ptr,
                                      unsigned wait_nr, struct __kernel_timespec *ts, sigset_t *sigmask);

// Wait / peek
int  io_uring_wait_cqe(struct io_uring *ring, struct io_uring_cqe **cqe_ptr);
int  io_uring_peek_cqe(struct io_uring *ring, struct io_uring_cqe **cqe_ptr);
int  io_uring_wait_cqes(struct io_uring *ring, struct io_uring_cqe **cqe_ptr,
                        unsigned wait_nr, struct __kernel_timespec *ts, sigset_t *sigmask);

// Mark CQE seen (advances cq_head)
void io_uring_cqe_seen(struct io_uring *ring, struct io_uring_cqe *cqe);

// Registration
int  io_uring_register_buffers(struct io_uring *ring, const struct iovec *iovecs, unsigned nr_iovecs);
int  io_uring_unregister_buffers(struct io_uring *ring);
int  io_uring_register_files(struct io_uring *ring, const int *files, unsigned nr_files);
int  io_uring_unregister_files(struct io_uring *ring);

// Probe
struct io_uring_probe *io_uring_get_probe_ring(struct io_uring *ring);
bool io_uring_opcode_supported(struct io_uring_probe *p, int op);
void io_uring_free_probe(struct io_uring_probe *probe);
```

---

## Glommio: Thread-per-Core in Rust

Glommio (DataDog's Rust library) models each CPU core as a dedicated async executor. No work-stealing between cores — data locality is preserved.

```toml
# Cargo.toml
[dependencies]
glommio = "0.8"
```

```rust
use glommio::{LocalExecutorBuilder, Placement};
use glommio::net::TcpListener;
use futures_lite::io::{AsyncReadExt, AsyncWriteExt};

fn main() {
    // Bind executor to CPU 0
    LocalExecutorBuilder::new(Placement::Fixed(0))
        .spawn(|| async move {
            let listener = TcpListener::bind("0.0.0.0:8080").unwrap();
            println!("Listening on :8080");

            loop {
                let (mut stream, _addr) = listener.accept().await.unwrap();
                glommio::spawn_local(async move {
                    let mut buf = vec![0u8; 4096];
                    match stream.read(&mut buf).await {
                        Ok(n) if n > 0 => {
                            let response = b"HTTP/1.1 200 OK\r\nContent-Length: 13\r\n\r\nHello, World!";
                            let _ = stream.write_all(response).await;
                        }
                        _ => {}
                    }
                }).detach();
            }
        })
        .unwrap()
        .join()
        .unwrap();
}
```

### Thread-per-core scaling

```rust
use glommio::{LocalExecutorBuilder, LocalExecutorPoolBuilder, Placement, PoolPlacement};

// Scale to N cores
LocalExecutorPoolBuilder::new(PoolPlacement::MaxSpread(num_cpus::get(), None))
    .on_all_shards(|| async move {
        let listener = TcpListener::bind("0.0.0.0:8080").unwrap();
        // SO_REUSEPORT lets all executors accept on same port
        loop {
            let (mut conn, _) = listener.accept().await.unwrap();
            glommio::spawn_local(handle_connection(conn)).detach();
        }
    })
    .unwrap()
    .join_all();
```

Each core handles its own connections independently. `SO_REUSEPORT` distributes incoming connections across cores at the kernel level. No `Arc<Mutex<_>>` needed.

---

## tokio-uring: Tokio's io_uring Backend

```toml
[dependencies]
tokio-uring = "0.5"
```

```rust
use tokio_uring::net::TcpListener;

fn main() {
    tokio_uring::start(async {
        let listener = TcpListener::bind("0.0.0.0:8080".parse().unwrap()).unwrap();
        loop {
            let (stream, _) = listener.accept().await.unwrap();
            tokio_uring::spawn(async move {
                let buf = vec![0u8; 4096];
                let (result, buf) = stream.read(buf).await;
                let n = result.unwrap();
                if n > 0 {
                    let response = b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\n\r\nOK";
                    let (_, _) = stream.write_all(response.to_vec()).await;
                }
            });
        }
    });
}
```

**Key difference from standard Tokio**: tokio-uring's `read`/`write` take ownership of the buffer and return it in the result tuple. This is required for correctness: the kernel needs the buffer to remain valid until the CQE arrives.

---

## io_uring Security: Container Restrictions

### The Threat Model

io_uring's shared memory model exposes kernel internals to userspace. Several CVEs have been found in io_uring:
- CVE-2022-1116: use-after-free in linked timeout
- CVE-2023-2163: BPF verifier bypass via io_uring
- CVE-2024-0565: out-of-bounds access in recv_multishot
- Jailbreak vectors: `io_uring` with `IORING_OP_OPENAT` can escape container namespaces in unpatched kernels

### Kubernetes seccomp profiles

The default Kubernetes seccomp profile (`RuntimeDefault`) does not block io_uring. A restrictive profile does:

```yaml
apiVersion: v1
kind: Pod
metadata:
  name: restricted-pod
  annotations:
    seccomp.security.alpha.kubernetes.io/pod: runtime/default
spec:
  securityContext:
    seccompProfile:
      type: Localhost
      localhostProfile: profiles/no-io-uring.json
  containers:
  - name: app
    image: myapp:1.0
```

```json
// profiles/no-io-uring.json
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "syscalls": [
    {
      "names": ["io_uring_setup", "io_uring_enter", "io_uring_register"],
      "action": "SCMP_ACT_ERRNO",
      "errnoRet": 38
    }
  ]
}
```

### Docker io_uring restrictions

```bash
# Default Docker: io_uring allowed (no seccomp profile blocks it)
# Custom seccomp profile that blocks io_uring:
docker run --security-opt seccomp=no-io-uring.json myapp

# Check if io_uring is available inside a container:
docker exec mycontainer bash -c "
  cat > /tmp/probe.c << 'EOF'
#include <sys/syscall.h>
#include <unistd.h>
#include <stdio.h>
int main() {
  int r = syscall(__NR_io_uring_setup, 1, NULL);
  printf(r < 0 ? \"blocked (errno=%d)\n\" : \"allowed\n\", -r);
}
EOF
  gcc /tmp/probe.c -o /tmp/probe && /tmp/probe"
```

### Google's recommendation (2023)

Google's container security team recommends disabling io_uring in containers unless explicitly required:

> "io_uring adds significant attack surface to the kernel. For containers that do not explicitly use io_uring, blocking it via seccomp reduces kernel attack surface with zero performance impact."

This is reflected in `gVisor`'s behavior: gVisor (Google's container sandbox) has limited io_uring support precisely because the shared-memory kernel interface conflicts with the sandbox model.

---

## Production Checklist

| Item | Recommendation |
|------|---------------|
| Kernel version | 5.15+ for production; 6.0+ for SEND_ZC |
| RLIMIT_MEMLOCK | Set to match registered buffer size |
| CQ size | 2× SQ or larger; monitor overflow flag |
| SQPOLL idle | 10,000ms for steady workloads; 1,000ms for bursty |
| Security | Apply seccomp profile if io_uring not needed |
| Error handling | Always check CQE res < 0; handle -ECANCELED from linked chains |
| Buffer lifecycle | Never reuse SEND_ZC buffers before notification CQE |
| CPU pinning | Pin SQPOLL thread to isolated CPU; use `SO_REUSEPORT` for multi-core |
| Monitoring | Track `io_uring_enter` calls/s; alert on CQ overflow |

---

## Ecosystem Summary

| Library/Runtime | Language | Model | io_uring features |
|----------------|----------|-------|------------------|
| liburing | C | Direct | All ops, probe, registration |
| io-uring (Rust crate) | Rust | Unsafe direct | SQ/CQ rings, ops |
| tokio-uring | Rust | Async owned-buffer | Networking + file I/O |
| Glommio | Rust | Thread-per-core async | Full io_uring, networking |
| monoio (ByteDance) | Rust | Thread-per-core async | Networking focus |
| io_uring-go | Go | Direct | Partial ops |
| Seastar | C++ | Thread-per-core | Full io_uring (ScyllaDB) |

---

## Debugging Production io_uring

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| tokio-uring panics: `buffer still in use` | Buffer was freed or reused before the CQE arrived | In tokio-uring, do not drop the buffer until the `(result, buf)` return tuple is received from the future |
| Glommio executor hangs on `accept().await` | A blocking operation inside a `spawn_local` task blocked the whole core | Avoid any blocking syscalls inside `spawn_local`; use only async Glommio APIs |
| `RLIMIT_MEMLOCK` error in containerized deployment | Container's default memlock limit is 64 KB; fixed buffer registration exceeds it | Add `--ulimit memlock=-1:-1` to Docker or set `securityContext.capabilities.add: ["IPC_LOCK"]` in Kubernetes |
| Container can escape via io_uring CVE on unpatched kernel | Known io_uring privilege escalation vulnerability not patched | Apply kernel update; block `io_uring_setup` via seccomp as an interim mitigation |
| `io_uring_setup` blocked by default Kubernetes seccomp | Pod uses `RuntimeDefault` seccomp and runtime blocks io_uring | Use a custom `Localhost` seccomp profile that explicitly allows the three io_uring syscalls |
| SEND_ZC notification CQE never arrives | Buffer was sent on a loopback socket; kernel uses the copy path for loopback | SEND_ZC only benefits external network paths; on loopback the kernel copies regardless |
| Glommio port conflict: bind fails with `EADDRINUSE` | Multiple executors binding the same port without `SO_REUSEPORT` | Call `setsockopt(SO_REUSEPORT)` before `bind`; Glommio's `TcpListener::bind` does this automatically |
| CQ overflow in production: completions dropped | Ring CQ sized too small for burst workload | Increase CQ with `IORING_SETUP_CQSIZE`; size it at 4× SQ; monitor `IORING_SQ_CQ_OVERFLOW` in production metrics |

### Diagnose each

```bash
# Check kernel version against known CVE ranges
uname -r
grep CONFIG_IO_URING /boot/config-$(uname -r)

# Check if io_uring is blocked inside a container
docker exec <container> bash -c "
cat > /tmp/t.c << 'EOF'
#include <sys/syscall.h>
#include <unistd.h>
#include <stdio.h>
int main() {
  int r = syscall(__NR_io_uring_setup, 1, NULL);
  printf(r < 0 ? \"blocked errno=%d\n\" : \"allowed\n\", -r);
}
EOF
gcc /tmp/t.c -o /tmp/t && /tmp/t"

# Monitor CQ overflow in production
bpftrace -e 'tracepoint:io_uring:io_uring_cqring_wait { @cq_waits = count(); }'

# Check RLIMIT_MEMLOCK for a process
cat /proc/<pid>/limits | grep -i locked
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the owned-buffer model in tokio-uring: why does `read(buf)` take ownership of `buf` and return it in the result tuple, and what happens to in-flight operations if you drop the buffer early?
2. Describe the Glommio thread-per-core model: what is `LocalExecutorBuilder`, what does `Placement::Fixed(n)` do, and why is there no `Arc<Mutex<_>>` needed?
3. How does `SO_REUSEPORT` enable multiple Glommio executors to accept connections on the same port without coordination?
4. Name three CVEs in io_uring and explain the class of vulnerability each represents (use-after-free, privilege escalation, out-of-bounds, etc.).
5. Write the seccomp JSON that blocks `io_uring_setup`, `io_uring_enter`, and `io_uring_register`, and explain when you would apply this profile.
6. What is the production recommendation for `RLIMIT_MEMLOCK` in containers that use fixed buffer registration, and how do you set it in a Kubernetes Pod spec?
7. Explain the two differences between `io_uring_submit_and_wait` and `io_uring_submit_and_wait_timeout` — when would you use each?
8. What kernel version minimum is recommended for production io_uring workloads, and what specific feature requires kernel 6.0+?

➡ The course challenges await — apply io_uring fundamentals and build a benchmarked server.
