# WASM vs Container Cold Start Benchmark

Benchmarks tell a story. This challenge puts real-looking cold start data in front of you and asks you to find the number that explains why WASM is used at the edge. The flag is hidden in plain sight inside the benchmark results.

## Mission

1. Run `bash setup.sh` — it creates a benchmark JSON at `~/.kube-dojo-work/webassembly-k8s/08-wasm-vs-container-benchmark/results.json`
2. Read the results carefully
3. Find the flag embedded in the data

## What the Benchmark Measures

The setup creates results from a simulated "time to first byte" benchmark:
- 100 cold starts measured for each runtime
- Metrics: mean, p50, p95, p99 latencies
- Runtimes compared: WASM (Wasmtime AOT), WASM (Wasmtime JIT), Go container, Node.js container, JVM container

## How to Read It

```bash
cat ~/.kube-dojo-work/webassembly-k8s/08-wasm-vs-container-benchmark/results.json
```

Look at the structure. Find the WASM AOT cold start mean latency. That value — interpreted as a number — is part of the flag.

## Hint

The flag is in the format `KUBE{wasm_cold_start_NNms_vs_container_MMMms}` where `NN` and `MMM` are numbers from the benchmark data. Read the JSON, find the right numbers, and assemble the flag.

## Why This Matters

The cold-start gap between WASM (1–15 ms) and containers (50–850 ms) is what makes WASM the right choice for:
- Edge functions at CDN PoPs (sub-millisecond routing decisions)
- Scale-to-zero serverless (no "cold start tax")
- Multi-tenant sandboxing at high density

Understanding these numbers — not just knowing they are "smaller" but knowing *how much* smaller and *why* — is what distinguishes an engineer who uses WASM from one who understands it.
