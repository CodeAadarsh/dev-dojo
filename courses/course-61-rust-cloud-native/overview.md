# Rust for Cloud-Native Engineering — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 30–40 h  
> **Prerequisites:** Proficiency in Go or Java, Basic Kubernetes and kubectl, Comfort with the command line and cargo  
> **Topics:** rust, systems, async, cloud-native, wasm, grpc, kubernetes, unsafe, tokio, tonic

---

## About This Course

A ground-up systems engineering course for SDEs who already know Go or Java and want to reach expert-level Rust. Nine modules progress from ownership and lifetime internals through async/Tokio runtime mechanics, structured error handling, allocator profiling, unsafe Rust and FFI, WASM/WASI compilation, Kubernetes operators with kube-rs, gRPC bidirectional streaming with tonic, and memory-safety auditing with Miri. Eight hands-on challenges demand working Rust code — from fixing broken lifetime annotations and completing a lock-free ring buffer that must pass cargo miri test, to wiring a full tonic bidi-stream integration test and writing a kube-rs controller that reconciles a custom resource into a ConfigMap. Every challenge ships a complete Cargo scaffold with failing tests; you make them pass.

---

## Modules

This course has **9 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Module 01 — Ownership & Borrowing Deep Dive


### Module 02: Module 02 — Async Rust & Tokio


### Module 03: Module 03 — Error Handling Patterns


### Module 04: Module 04 — Performance Profiling


### Module 05: Module 05 — Unsafe Rust & FFI


### Module 06: Module 06 — WASM Compilation


### Module 07: Module 07 — Kubernetes Operator in Rust


### Module 08: Module 08 — gRPC with Tonic


### Module 09: Module 09 — Memory Safety Audit


---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Lifetime Puzzle | Hard | verifier | 45 min | 40 pts |
| 2 | Async Channel Pipeline | Hard | verifier | 60 min | 45 pts |
| 3 | Custom Error Types | Medium | verifier | 40 min | 30 pts |
| 4 | Unsafe Ring Buffer | Insane | verifier | 90 min | 60 pts |
| 5 | WASM String Filter | Hard | verifier | 60 min | 45 pts |
| 6 | gRPC Bidirectional Stream | Hard | verifier | 75 min | 50 pts |
| 7 | Kubernetes Operator Reconcile | Insane | verifier | 90 min | 60 pts |
| 8 | Criterion Benchmark | Medium | verifier | 45 min | 30 pts |

### Challenge Objectives

**1. Lifetime Puzzle:** Fix broken lifetime annotations on a struct and its methods so that the project compiles and all tests pass.
**2. Async Channel Pipeline:** Implement a 3-stage async pipeline using tokio mpsc channels that processes 1000 items in order and verifies throughput.
**3. Custom Error Types:** Implement three domain error types and unify them into a top-level AppError enum with From<> conversions so the ? operator works across all boundaries.
**4. Unsafe Ring Buffer:** Complete a lock-free ring buffer implementation using unsafe Rust and make it pass both cargo test and cargo miri test.
**5. WASM String Filter:** Compile a Rust string-transformation function to wasm32-wasi and verify the .wasm binary exports the expected function symbol.
**6. gRPC Bidirectional Stream:** Implement both server and client for a bidirectional gRPC streaming RPC using tonic, and make the integration test pass.
**7. Kubernetes Operator Reconcile:** Deploy a CRD, write a kube-rs controller that reconciles it by creating a ConfigMap, and verify the ConfigMap exists when a CRD instance is applied.
**8. Criterion Benchmark:** Write a Criterion benchmark that measures both sorting implementations and proves which is faster for pre-sorted input.

---

## Suggested Learning Order

```
Module 1: Module 01 — Ownership & Borrowing Deep Dive
  ↓
Module 2: Module 02 — Async Rust & Tokio
  ↓
Module 3: Module 03 — Error Handling Patterns
  ↓
Module 4: Module 04 — Performance Profiling
  ↓
Module 5: Module 05 — Unsafe Rust & FFI
  ↓
Module 6: Module 06 — WASM Compilation
  ↓
Module 7: Module 07 — Kubernetes Operator in Rust
  ↓
Module 8: Module 08 — gRPC with Tonic
  ↓
Module 9: Module 09 — Memory Safety Audit
  ↓
Challenge 1: Lifetime Puzzle
  ↓
Challenge 2: Async Channel Pipeline
  ↓
Challenge 3: Custom Error Types
  ↓
Challenge 4: Unsafe Ring Buffer
  ↓
Challenge 5: WASM String Filter
  ↓
Challenge 6: gRPC Bidirectional Stream
  ↓
Challenge 7: Kubernetes Operator Reconcile
  ↓
Challenge 8: Criterion Benchmark
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
