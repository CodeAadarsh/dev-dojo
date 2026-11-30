#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/04-wasmtime-embedding"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Wasmtime Host Embedding"

[ -d "$WORK_DIR" ] || fail "Project not found at $WORK_DIR — run setup.sh first"
[ -f "$WORK_DIR/src/main.rs" ] || fail "src/main.rs not found — run setup.sh first"

command -v cargo >/dev/null 2>&1 || fail "cargo not found — install Rust: https://rustup.rs"

grep -q "TODO 1" "$WORK_DIR/src/main.rs" && fail "TODO 1 is not yet implemented in src/main.rs — implement the log host function"
grep -q "TODO 2" "$WORK_DIR/src/main.rs" && fail "TODO 2 is not yet implemented in src/main.rs — implement the add function call"

echo "    Running cargo test..."
cd "$WORK_DIR"
OUTPUT=$(cargo test 2>&1) || {
  echo "$OUTPUT" >&2
  fail "cargo test failed — check the test output above"
}

echo "$OUTPUT" | grep -q "test_add_via_wasm ... ok"      || fail "test_add_via_wasm did not pass"
echo "$OUTPUT" | grep -q "test_log_host_function ... ok"  || fail "test_log_host_function did not pass"
echo "$OUTPUT" | grep -q "test_mul_via_wasm ... ok"       || fail "test_mul_via_wasm did not pass"

echo ""
echo "==> All 3 Wasmtime embedding tests passed."
echo "    Host function (log) correctly reads from WASM linear memory."
echo "    Exported add(10,32) = 42 via get_typed_func."
echo ""
echo "KUBE{wasmtime_host_calls_add_via_linker}"
