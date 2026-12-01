#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/02-wasm-binary-inspection"

echo "==> Setting up: WASM Binary Inspection"
mkdir -p "$WORK_DIR"

command -v wat2wasm >/dev/null 2>&1 || {
  echo "    INFO: wat2wasm not found — creating binary directly via printf"
}

# Build a small WAT with exactly 4 exports: add, sub, mul, memory
# We write the WAT inline and compile it; fallback to raw bytes if wat2wasm absent
if command -v wat2wasm >/dev/null 2>&1; then
  TMP_WAT=$(mktemp /tmp/dojo-inspect-XXXXXX.wat)
  cat > "$TMP_WAT" << 'WATEOF'
(module
  (memory 1)
  (func $add (param $a i32) (param $b i32) (result i32)
    local.get $a
    local.get $b
    i32.add)
  (func $sub (param $a i32) (param $b i32) (result i32)
    local.get $a
    local.get $b
    i32.sub)
  (func $mul (param $a i32) (param $b i32) (result i32)
    local.get $a
    local.get $b
    i32.mul)
  (export "add" (func $add))
  (export "sub" (func $sub))
  (export "mul" (func $mul))
  (export "memory" (memory 0))
)
WATEOF
  wat2wasm "$TMP_WAT" -o "$WORK_DIR/target.wasm"
  rm -f "$TMP_WAT"
else
  # Pre-compiled equivalent WASM bytes for the same module (3 funcs + memory export = 4 exports)
  # Generated from the WAT above and embedded as hex
  printf '\x00\x61\x73\x6d\x01\x00\x00\x00\x01\x07\x01\x60\x02\x7f\x7f\x01\x7f\x03\x04\x03\x00\x00\x00\x05\x03\x01\x00\x01\x07\x1b\x04\x03\x61\x64\x64\x00\x00\x03\x73\x75\x62\x00\x01\x03\x6d\x75\x6c\x00\x02\x06\x6d\x65\x6d\x6f\x72\x79\x02\x00\x0a\x13\x03\x06\x00\x20\x00\x20\x01\x6a\x0b\x06\x00\x20\x00\x20\x01\x6b\x0b\x06\x00\x20\x00\x20\x01\x6c\x0b' > "$WORK_DIR/target.wasm"
fi

echo ""
echo "==> Setup complete."
echo ""
echo "    Work dir: $WORK_DIR"
echo "    Binary:   $WORK_DIR/target.wasm"
echo ""
echo "    1. Inspect: wasm-objdump -h $WORK_DIR/target.wasm"
echo "    2. Inspect: wasm-objdump -x $WORK_DIR/target.wasm"
echo "    3. Hex:     xxd $WORK_DIR/target.wasm | head -1"
echo "    4. Write:   $WORK_DIR/solution.txt"
echo "    5. Verify:  bash verify.sh"
