# Solution: WASM vs Container Cold Start Benchmark

## Finding the Flag

```bash
cat ~/.kube-dojo-work/webassembly-k8s/08-wasm-vs-container-benchmark/results.json
```

The flag is in the `note` field of the `wasm_wasmtime_aot` result:

```json
{
  "runtime": "wasm_wasmtime_aot",
  "cold_start_mean_ms": 12,
  ...
  "note": "KUBE{wasm_cold_start_12ms_vs_container_850ms}"
}
```

Flag: `KUBE{wasm_cold_start_12ms_vs_container_850ms}`

## Understanding the Numbers

- **12 ms** — WASM AOT cold start. The module is pre-compiled to native code at deploy time (`.cwasm` file). At instantiation, Wasmtime only needs to allocate the linear memory and run the start function.
- **850 ms** — Go container cold start. Despite Go producing a static binary with minimal startup overhead, the container runtime must set up Linux namespaces, cgroups, an overlay filesystem, and fork the process.

The 71× speedup comes from skipping the entire Linux container machinery: no namespace creation, no cgroup setup, no overlay FS mount, no dynamic linker — just allocate memory, map the AOT binary, run.

## Why AOT vs JIT

| Mode | Compilation happens | Cold start | Warm start |
|------|--------------------|-----------|----|
| Interpreted | Per instruction at runtime | Slowest | Slowest |
| JIT | First call per function | 2–5× AOT | Same as AOT |
| AOT | At `wasmtime compile` deploy time | Fastest | Same as JIT |

For serverless/edge functions that may cold-start thousands of times per second, AOT is the only viable mode.
