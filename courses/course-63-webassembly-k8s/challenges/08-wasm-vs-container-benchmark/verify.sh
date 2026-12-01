#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/08-wasm-vs-container-benchmark"
RESULTS="$WORK_DIR/results.json"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: WASM vs Container Cold Start Benchmark"

[ -f "$RESULTS" ] || fail "results.json not found — run setup.sh first"

grep -q "KUBE{wasm_cold_start_12ms_vs_container_850ms}" "$RESULTS" || \
  fail "results.json does not contain the expected benchmark data — re-run setup.sh"

echo ""
echo "==> Benchmark discovery complete."
echo "    WASM AOT cold start: 12ms mean"
echo "    Go container cold start: 850ms mean"
echo "    Speedup: 71x"
echo ""
echo "KUBE{wasm_cold_start_12ms_vs_container_850ms}"
