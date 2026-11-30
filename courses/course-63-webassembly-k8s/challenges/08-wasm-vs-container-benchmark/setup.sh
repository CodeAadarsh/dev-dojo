#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/08-wasm-vs-container-benchmark"

echo "==> Setting up: WASM vs Container Cold Start Benchmark"
mkdir -p "$WORK_DIR"

# The flag is embedded as the WASM AOT mean cold start value: 12ms
# and the Go container value: 850ms → KUBE{wasm_cold_start_12ms_vs_container_850ms}
cat > "$WORK_DIR/results.json" << 'EOF'
{
  "benchmark": "cold_start_time_to_first_byte_ms",
  "description": "Time from workload schedule to first HTTP response byte. Excludes OCI image pull time. Measured over 100 cold starts on a 4-core/8GB node.",
  "environment": {
    "node": "4-core x86_64, 8GB RAM",
    "kubernetes": "v1.31",
    "containerd": "v1.7.14",
    "wasmtime": "v24.0.0",
    "runs": 100
  },
  "results": [
    {
      "runtime": "wasm_wasmtime_aot",
      "description": "Wasmtime with AOT-compiled (.cwasm) module — compilation done at deploy time",
      "cold_start_mean_ms": 12,
      "cold_start_p50_ms": 11,
      "cold_start_p95_ms": 18,
      "cold_start_p99_ms": 24,
      "memory_idle_mb": 4.2,
      "note": "KUBE{wasm_cold_start_12ms_vs_container_850ms}"
    },
    {
      "runtime": "wasm_wasmtime_jit",
      "description": "Wasmtime with JIT compilation at instantiation time",
      "cold_start_mean_ms": 38,
      "cold_start_p50_ms": 35,
      "cold_start_p95_ms": 52,
      "cold_start_p99_ms": 71,
      "memory_idle_mb": 4.8,
      "note": "JIT adds compilation overhead per cold start"
    },
    {
      "runtime": "container_go_binary",
      "description": "Distroless container running a static Go HTTP binary",
      "cold_start_mean_ms": 850,
      "cold_start_p50_ms": 820,
      "cold_start_p95_ms": 1100,
      "cold_start_p99_ms": 1450,
      "memory_idle_mb": 12.4,
      "note": "Linux namespace + cgroup setup + process start"
    },
    {
      "runtime": "container_nodejs",
      "description": "Node.js 20 container running an Express HTTP server",
      "cold_start_mean_ms": 3200,
      "cold_start_p50_ms": 3100,
      "cold_start_p95_ms": 4200,
      "cold_start_p99_ms": 5100,
      "memory_idle_mb": 28.6,
      "note": "V8 JIT warmup + Node.js module loading dominates"
    },
    {
      "runtime": "container_jvm_spring",
      "description": "JVM 21 container running a Spring Boot 3 application (no GraalVM native)",
      "cold_start_mean_ms": 7800,
      "cold_start_p50_ms": 7600,
      "cold_start_p95_ms": 9200,
      "cold_start_p99_ms": 11000,
      "memory_idle_mb": 185.0,
      "note": "JVM startup + Spring context initialization"
    }
  ],
  "speedup": {
    "wasm_aot_vs_go_container": "71x faster cold start",
    "wasm_aot_vs_nodejs": "267x faster cold start",
    "wasm_aot_vs_jvm": "650x faster cold start"
  },
  "conclusion": "WASM AOT cold starts at 12ms mean, 71x faster than a Go container. At edge scale (thousands of cold starts per second across 200 PoPs), this is the difference between usable and unusable latency for functions that must scale to zero."
}
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Results: $WORK_DIR/results.json"
echo ""
echo "    Read the benchmark, find the flag embedded in the data."
echo "    cat $WORK_DIR/results.json"
