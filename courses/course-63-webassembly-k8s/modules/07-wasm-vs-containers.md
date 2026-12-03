# WASM vs Containers: Startup Time, Memory, Isolation, and Use Cases

> **Module 07 · Course 63** — WASM and containers are complementary, not competing. This module gives you the data and reasoning to decide when to use each, covering cold-start latency benchmarks, memory footprint, the structural differences in isolation models, and the workload categories where WASM excels.

---

## Cold-Start Latency

Cold-start is the time from "schedule this workload" to "first request served." It is the decisive metric for serverless, edge, and function-as-a-service workloads.

### Why Containers Are Slow to Start

A container cold start involves:
1. OCI image pull (unless cached): 100 MB image → 1–10 s on a warm registry, up to 60 s cold
2. Overlay FS setup (UnionFS/overlayfs): 20–80 ms
3. Linux namespace and cgroup setup: 5–20 ms
4. Process launch (`/bin/sh`, glibc init, dynamic linker): 20–200 ms
5. Application framework init (Node.js V8 JIT, JVM warmup, etc.): 100 ms–5 s

Excluding image pull, a minimal container (distroless + Go binary) starts in ~50 ms. A JVM-based container starts in 1–5 s.

### Why WASM Is Fast

A WASM cold start involves:
1. OCI artifact pull (the `.wasm` file, often 1–5 MB): ~10–50 ms with a fast registry
2. Wasmtime AOT compilation (if pre-compiled to `.cwasm`): ~1 ms (compilation done at deploy time)
3. Wasmtime JIT compilation (if interpreting `.wasm`): 2–8 ms for a small module
4. WASM instantiation (memory zeroing, global init, running start function): 1–5 ms

**Total cold start: 1–15 ms for a Spin/Wasmtime HTTP handler.**

Fermyon's benchmarks (2023): their Spin HTTP component cold starts at ~1 ms with AOT, ~12 ms with JIT, versus 50–500 ms for an equivalent Go container.

```
Cold Start Comparison (HTTP handler, no image pull):
─────────────────────────────────────────────────
  WASM (Wasmtime AOT)      ■  1 ms
  WASM (Wasmtime JIT)      ■■■  12 ms
  Container (Go binary)    ■■■■■■■■■  85 ms
  Container (Node.js)      ■■■■■■■■■■■■■■■■  320 ms
  Container (JVM)          ■■■■■■■■■■■■■■■■■■■■■■■■■■■■■■  1800 ms
```

---

## Memory Footprint

### Container Memory Baseline

A minimal container running a Go HTTP server:
- Go runtime: ~5 MB
- glibc (if CGO) or static binary: 0
- OS library overhead: ~2 MB
- Kubernetes pause container: ~600 KB
- **Total: 7–15 MB at idle**

A Node.js container:
- V8 heap minimum: ~15 MB
- Node.js standard library: ~3 MB
- **Total: 18–30 MB at idle**

### WASM Memory Baseline

A Spin HTTP handler in Rust:
- Wasmtime runtime overhead: ~3 MB (shared across instances if using `Module` caching)
- WASM linear memory (initial): 64 KB (1 page, as declared by the module)
- Module code (JIT-compiled native code): 0.5–2 MB
- **Total: 3–5 MB per instance**

With 1,000 concurrent WASM instances sharing the same compiled `Module` object in Wasmtime, only the per-instance linear memory (64 KB each) adds up. The compiled code is shared: 1,000 instances cost ~65 MB, not 1,000 × 5 MB.

---

## Isolation Model Comparison

| Property | Linux Container | WASM Module |
|----------|----------------|-------------|
| Kernel sharing | Shares host kernel | No kernel calls |
| Namespace isolation | PID, net, mnt, uts, ipc, user | N/A — no namespaces |
| Memory isolation | Kernel enforces via MMU + namespaces | Runtime enforces; out-of-bounds traps |
| Syscall surface | Linux syscall table (~300 calls, filtered by seccomp) | WASI (~50 functions, opt-in) |
| Escape vectors | Kernel CVE, namespace escape, privileged container | Runtime bug (Wasmtime, WASMEdge) |
| Multi-tenancy density | 10s–100s per node (memory/CPU bound) | 1,000s per node |
| Lateral movement | Via shared network stack / CNI | No network unless WASI:sockets granted |
| Root inside sandbox | Possible (uid 0 in namespace) | No concept of uid — WASM has no users |

### No Shared Kernel State

This is the key structural difference. Containers share the host kernel:
- A kernel vulnerability can be exploited from inside a container
- A container with `SYS_ADMIN` capability can interact with kernel subsystems
- `/proc`, `/sys`, `ioctl` are kernel interfaces accessible from containers

WASM modules do not call the kernel at all. They call the *runtime's* ABI (Wasmtime's C API, WASMEdge's plugin API). The runtime translates those calls to syscalls on behalf of the module. The module cannot call the kernel directly:

```
Container:  process → Linux syscall table → kernel
WASM:       module → runtime ABI → runtime → Linux syscall table → kernel
```

The runtime is an additional trust boundary. Even if a WASM module finds a way to call arbitrary integers in the linear memory or corrupt its own stack, it cannot reach beyond what the runtime exposes.

---

## CPU Overhead

WASM code runs at near-native speed with an optimizing JIT (Cranelift in Wasmtime, LLVM in Wasmer):
- Simple numeric computation: within 1.1–1.3× of native C
- Memory-intensive workloads: 1.1–1.5× due to bounds check elimination not being as effective as in C
- I/O-bound workloads: indistinguishable (the I/O wait dominates)

The bounds check overhead is real but bounded. Wasmtime's Cranelift uses virtual memory tricks (guard pages at the end of linear memory) to eliminate bounds checks for most loads/stores at the cost of a fixed virtual address reservation.

---

## When to Choose WASM

WASM is a better fit than a container when:

### Edge and CDN Functions
- Cloudflare Workers, Fastly Compute, Akamai EdgeWorkers — these run JavaScript or WASM at 200+ PoPs.
- Cold start matters: a user hitting an edge node in Singapore should not wait 500 ms for a container to start.
- WASM's 1 ms cold start is the difference between an edge function feeling instant vs feeling like a round-trip.

### Plugin Systems and Sandboxed Extensions
- Envoy's WASM filter API: HTTP filters written in Rust/C++ that run inside the Envoy process, sandboxed.
- OPA (Open Policy Agent) uses WASM for portable policy evaluation.
- Databases (SingleStore, ClickHouse) allow user-defined functions as WASM modules.
- The plugin cannot crash the host process or leak host memory — the sandbox is structural.

### Serverless Functions with No Idle Time
- Traditional FaaS (Lambda, Cloud Functions) charges for cold starts.
- WASM FaaS (Fermyon Cloud, Cloudflare Workers) has cold starts in the single-digit millisecond range, making "always cold" economically viable.

### Multi-Tenant Compute with Strict Isolation
- Running 10,000 customer-submitted functions on 50 nodes — each in its own WASM sandbox.
- Container density: ~100 per node. WASM density: 1,000–10,000 per node.
- No shared kernel state means one tenant's bug cannot affect another's.

---

## When to Choose Containers

Containers remain the better choice when:

1. **Large stateful workloads**: databases, ML training, media encoding — benefit from OS-level optimizations (io_uring, hugepages) not available through WASI.
2. **Legacy application portability**: existing binaries with dynamic linking, OS-specific system calls.
3. **Full Linux toolchain**: applications using `fork`, `exec`, inter-process signals, `/proc`.
4. **GPU/accelerator access**: CUDA, ROCm, NPUs — no WASM interface for these yet.
5. **Long-running daemons**: services that maintain persistent in-memory state across millions of requests benefit less from WASM's restart-per-invocation model.

---

## The Hybrid Model

The emerging pattern is not "WASM replaces containers" but "WASM for the hot path, containers for the stateful tier":

```
Internet → WASM HTTP handler (Spin, 1 ms cold start)
                │
                ├── Cache hit → respond immediately
                └── Cache miss → call container service (Postgres, Redis)
```

The WASM handler handles request fanout at the edge. The container services handle state. Each does what it is best at.

---

## Key Takeaways

1. WASM cold starts are 1–15 ms; containers are 50 ms–5 s. The gap grows with application complexity.
2. WASM memory density is 10–100× higher than containers because the JIT-compiled code is shared across instances.
3. Containers share the host kernel — a kernel CVE is a container escape vector. WASM has no kernel calls.
4. WASI's opt-in capability model means a WASM module has no ambient authority — it can only do what was explicitly granted.
5. WASM is ideal for edge functions, plugin sandboxes, and high-density serverless. Containers are better for stateful, GPU-accelerated, or legacy workloads.
6. The hybrid model — WASM for the stateless hot path, containers for the stateful tier — combines the best of both.

---

## Debugging WASM vs Container Performance Issues

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| WASM cold start is slower than expected (>50 ms) | JIT compilation at request time instead of AOT | Pre-compile with `wasmtime compile module.wasm -o module.cwasm`; deploy the `.cwasm` |
| WASM instance uses 50 MB+ memory | Multiple `Engine` instances created instead of one shared | Create one `Engine` per process and one `Module` per component type; share them across `Store` instances |
| WASM and container throughput are similar at low concurrency | At low concurrency, cold start and syscall overhead do not dominate | Benchmark at high concurrency (1000+ connections) where the WASM density advantage appears |
| Edge function latency is high despite WASM | WASM execution is fast but the module makes outbound HTTP calls to distant origin | Cache responses at the edge; call a nearby replica via `wasi:http/outgoing-handler` |
| Application needs GPU — WASM not suitable | No WASM GPU interface; `wasi:nn` supports inference but not training | Use a container with CUDA/ROCm; WASM cannot access GPU directly |
| Security claim "WASM is safer than containers" overstated | Runtime CVEs exist (Wasmtime, WASMEdge); the runtime itself is the attack surface | Keep runtime version current; apply seccomp to restrict syscalls the runtime should not make |
| WASM module exits immediately with no output | Command module's `_start` returned or called `proc_exit(0)` before doing work | Ensure the module is a reactor with `_initialize` and exported handler functions, not a command |

### Diagnose each

```bash
# Measure WASM cold start with AOT
time wasmtime --allow-precompiled module.cwasm

# Measure container cold start
time docker run --rm alpine:3.19 /bin/true

# Pre-compile for AOT deployment
wasmtime compile module.wasm -o module.cwasm
ls -lh module.cwasm

# Profile WASM execution cost
wasmtime --fuel 10000000 --stats module.wasm
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the typical cold-start latency for a WASM module with Wasmtime AOT, with Wasmtime JIT, and for an equivalent Go container.
2. Explain why 1,000 WASM instances can share one process's memory more efficiently than 1,000 container processes — what specifically is shared?
3. Describe the structural difference between container isolation (namespaces + seccomp) and WASM isolation — what is the attack surface in each case?
4. Name three workload categories where WASM is clearly superior to containers and explain why for each.
5. Name three workload categories where containers remain the better choice and explain the specific WASM limitation for each.
6. What is the hybrid architecture pattern — what handles the stateless hot path, and what handles the stateful tier?
7. Explain how WASM's "no kernel calls" property reduces the blast radius of an exploit compared to a standard Linux container.
8. How does WASM's memory density advantage work at scale — if 1,000 Wasmtime instances share the same `Module` object, what is the per-instance marginal memory cost?

➡ The course challenges await — apply WASM fundamentals in the lab cluster.
