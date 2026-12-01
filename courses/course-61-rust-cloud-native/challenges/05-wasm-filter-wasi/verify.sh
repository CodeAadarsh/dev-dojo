#!/usr/bin/env bash
# Verifier for challenge 05-wasm-filter-wasi
set -uo pipefail

SLUG="05-wasm-filter-wasi"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
WASM="$WORK/target/wasm32-wasi/release/wasm-filter.wasm"
FLAG='KUBE{wasm_filter_exported}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK" ]]           || fail "work directory missing — run setup.sh first"
[[ -f "$WORK/Cargo.toml" ]] || fail "Cargo.toml missing"
[[ -f "$WORK/src/main.rs" ]] || fail "src/main.rs missing"

# Check the TODO is removed
grep -q "TODO:" "$WORK/src/main.rs" && fail "src/main.rs still contains TODO comments — implement the transformation"
grep -q "line.clone()" "$WORK/src/main.rs" && fail "src/main.rs still uses the placeholder (line.clone()) — replace it with the real transformation"

[[ -f "$WASM" ]] || fail ".wasm file not found at $WASM — run: cargo build --target wasm32-wasi --release"

echo "WASM file found: $WASM"

# Check exports using wasm-objdump (wabt) if available, otherwise use strings
if command -v wasm-objdump >/dev/null 2>&1; then
  echo "Checking WASM exports with wasm-objdump..."
  wasm-objdump -x "$WASM" | grep -q "_start" || fail ".wasm does not export _start (WASI entry point)"
  echo "  _start export found"
else
  echo "wasm-objdump not found; checking with strings..."
  strings "$WASM" | grep -q "_start" || fail "_start symbol not found in .wasm binary"
  echo "  _start found via strings"
fi

# If wasmtime is available, run the binary and validate output
if command -v wasmtime >/dev/null 2>&1; then
  echo "wasmtime found — running functional test..."
  actual=$(echo "hello world foo" | wasmtime "$WASM" 2>/dev/null)
  expected="FOO WORLD HELLO"
  [[ "$actual" == "$expected" ]] || fail "output mismatch: expected '$expected', got '$actual'"
  echo "  Functional test passed: 'hello world foo' → '$actual'"
else
  echo "wasmtime not installed — skipping functional test (export check is sufficient)"
fi

echo
echo "WASM binary exports verified. Submit this flag:"
echo
echo "    $FLAG"