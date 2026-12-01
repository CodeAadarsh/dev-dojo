#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/01-wat-linear-memory"
WAT="$WORK_DIR/solution.wat"
WASM="$WORK_DIR/solution.wasm"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: WAT Linear Memory Store & Load"

[ -f "$WAT" ] || fail "solution.wat not found at $WAT — run setup.sh first"

grep -q "i32.store" "$WAT" || fail "solution.wat must contain an i32.store instruction"
grep -q "i32.load"  "$WAT" || fail "solution.wat must contain an i32.load instruction"
grep -q "0xDEAD\|57005" "$WAT" || fail "solution.wat must store the value 0xDEAD (57005)"

command -v wat2wasm >/dev/null 2>&1 || fail "wat2wasm not found — install WABT: brew install wabt"
command -v wasmtime >/dev/null 2>&1 || fail "wasmtime not found — install: brew install wasmtime"

echo "    Compiling WAT to WASM..."
wat2wasm "$WAT" -o "$WASM" || fail "wat2wasm compilation failed — check your WAT syntax"

echo "    Running WASM module..."
RESULT=$(wasmtime --invoke roundtrip "$WASM" 2>/dev/null) || fail "wasmtime execution failed — check the WAT is valid"

RESULT_TRIMMED=$(echo "$RESULT" | tr -d '[:space:]')
[ "$RESULT_TRIMMED" = "57005" ] || fail "roundtrip() returned '$RESULT_TRIMMED', expected '57005' (0xDEAD)"

echo ""
echo "==> Store/load roundtrip verified. i32 0xDEAD survived linear memory."
echo ""
echo "KUBE{wat_stores_i32_at_linear_memory_offset_0}"
