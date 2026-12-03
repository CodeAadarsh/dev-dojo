# WebAssembly & WASM on Kubernetes — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Courses 01, 03, Basic Rust or C (reading level), Comfort with Kubernetes Pods and CRDs  
> **Topics:** wasm, webassembly, kubernetes, wasi, edge, spin, wasmtime, kwasm, component-model

---

## About This Course

WebAssembly is escaping the browser. This course covers the full WASM stack from the binary format's magic bytes and section layout, through WASI's capability-based filesystem and socket model, to running WASM workloads directly in Kubernetes via the KWasm operator and RuntimeClass. You will write WAT by hand, embed Wasmtime in Rust, build Fermyon Spin HTTP components, and compare WASM cold-start latency against container startup — building the mental model needed to decide when WASM replaces containers, when it augments them, and what the emerging Component Model means for portable, composable cloud functions.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: WASM Fundamentals: Binary Format, Linear Memory, and the Sandbox Model

> **Module 01 · Course 63** — Before running WASM anywhere, you need to understand what a `.wasm` file actually is. This module covers the binary encoding, section layout, the linear memory model, and why the sandbox is structurally different from a container.

### Module 02: WAT Text Format: Writing WebAssembly by Hand

> **Module 02 · Course 63** — The WebAssembly text format (WAT) is the human-readable representation of a `.wasm` binary. Writing WAT by hand gives you direct control over every instruction and builds the intuition you need to read compiler output, debug WASM, and understand what high-level languages actually compile to.

### Module 03: Wasmtime & WASMEdge: Embedding Runtimes and the Component Model

> **Module 03 · Course 63** — Wasmtime and WASMEdge are production-grade WASM runtimes. This module covers how to embed them in Rust, Go, and Python, how the Component Model raises WASM from a stack machine to a typed interface system, and what WASM interface types mean for language-agnostic composition.

### Module 04: WASI: The WebAssembly System Interface

> **Module 04 · Course 63** — WASI (WebAssembly System Interface) is what turns a pure computation sandbox into a system-level runtime. This module covers the capability model, file system access, clocks, sockets, the difference between WASI preview 1 and preview 2, and the distinction between reactor and command modules.

### Module 05: Spin & Cloud WASM: Fermyon Spin Framework

> **Module 05 · Course 63** — Fermyon Spin is the most developer-friendly way to build and deploy WASM cloud applications. This module covers the Spin programming model, HTTP and Redis triggers, component composition, and the SpinApp CRD for deploying Spin apps on Kubernetes.

### Module 06: KWasm Operator: Running WASM Workloads in Kubernetes

> **Module 06 · Course 63** — The KWasm operator provisions WASM-capable nodes in a Kubernetes cluster by installing containerd shims. This module covers the architecture, the RuntimeClass resource, running WASM Pods alongside containers, and the OCI artifact model for WASM workloads.

### Module 07: WASM vs Containers: Startup Time, Memory, Isolation, and Use Cases

> **Module 07 · Course 63** — WASM and containers are complementary, not competing. This module gives you the data and reasoning to decide when to use each, covering cold-start latency benchmarks, memory footprint, the structural differences in isolation models, and the workload categories where WASM excels.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | WAT Linear Memory Store & Load | Hard | verifier | 40 min | 100 pts |
| 2 | WASM Binary Inspection | Medium | verifier | 25 min | 75 pts |
| 3 | WASI File Read via Preopened Directory | Hard | verifier | 45 min | 100 pts |
| 4 | Wasmtime Host Embedding | Hard | verifier | 50 min | 100 pts |
| 5 | Spin HTTP Component | Hard | verifier | 50 min | 100 pts |
| 6 | KWasm RuntimeClass and Pod Spec | Insane | verifier | 60 min | 200 pts |
| 7 | Component Model WIT Interface | Insane | verifier | 70 min | 200 pts |
| 8 | WASM vs Container Cold Start Benchmark | Medium | discovery | 20 min | 50 pts |

### Challenge Objectives

**1. WAT Linear Memory Store & Load:** Write a WAT function that stores an i32 value at address 0 of linear memory, then loads it back and returns it. Compile with wat2wasm and verify execution produces the correct output.
**2. WASM Binary Inspection:** Use wasm-objdump to inspect a pre-built .wasm binary. Find the magic bytes, count the number of exported functions, and record your answers in the solution file.
**3. WASI File Read via Preopened Directory:** Run a pre-built WASM binary that reads a file via WASI. Grant the correct directory capability using wasmtime --dir and capture the output. The binary reads /data/secret.txt and prints its contents.
**4. Wasmtime Host Embedding:** Complete a Rust host program that embeds Wasmtime, provides a host import function, and calls an exported WASM function. The scaffold has two TODO comments you must implement.
**5. Spin HTTP Component:** Implement a Spin HTTP component in Rust that returns a JSON body with a specific shape when GET /api/status is called. Use spin build to compile and verify the component artifact.
**6. KWasm RuntimeClass and Pod Spec:** Deploy the kwasm-operator to a kind cluster and create a RuntimeClass resource named 'wasmtime'. Then write a Pod spec that references it. The verifier checks both resources exist and are correctly configured.
**7. Component Model WIT Interface:** Implement a WIT interface defined by setup.sh. Write a Rust implementation, compile it to a WASM component using cargo component, and verify the component exports the expected interface via wasm-tools component wit.
**8. WASM vs Container Cold Start Benchmark:** Read the benchmark results JSON created by setup.sh. Find the WASM cold start time, understand why it is dramatically lower than the container cold start time, and extract the flag embedded in the data.

---

## Suggested Learning Order

```
Module 1: WASM Fundamentals: Binary Format, Linear Memory, and the Sandbox Model
  ↓
Module 2: WAT Text Format: Writing WebAssembly by Hand
  ↓
Module 3: Wasmtime & WASMEdge: Embedding Runtimes and the Component Model
  ↓
Module 4: WASI: The WebAssembly System Interface
  ↓
Module 5: Spin & Cloud WASM: Fermyon Spin Framework
  ↓
Module 6: KWasm Operator: Running WASM Workloads in Kubernetes
  ↓
Module 7: WASM vs Containers: Startup Time, Memory, Isolation, and Use Cases
  ↓
Challenge 1: WAT Linear Memory Store & Load
  ↓
Challenge 2: WASM Binary Inspection
  ↓
Challenge 3: WASI File Read via Preopened Directory
  ↓
Challenge 4: Wasmtime Host Embedding
  ↓
Challenge 5: Spin HTTP Component
  ↓
Challenge 6: KWasm RuntimeClass and Pod Spec
  ↓
Challenge 7: Component Model WIT Interface
  ↓
Challenge 8: WASM vs Container Cold Start Benchmark
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
