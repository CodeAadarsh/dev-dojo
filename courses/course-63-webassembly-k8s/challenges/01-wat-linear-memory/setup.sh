#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/01-wat-linear-memory"

echo "==> Setting up: WAT Linear Memory Store & Load"
mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/solution.wat" << 'WATEOF'
(module
  (memory 1)

  (func $roundtrip (result i32)
    ;; store 0xDEAD (57005) at address 0
    ;; YOUR CODE HERE

    ;; load it back from address 0
    ;; YOUR CODE HERE
  )

  (export "roundtrip" (func $roundtrip))
  (export "memory" (memory 0))
)
WATEOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Work dir:  $WORK_DIR"
echo "    Template:  $WORK_DIR/solution.wat"
echo ""
echo "    1. Edit solution.wat — implement the roundtrip function"
echo "    2. Compile: wat2wasm $WORK_DIR/solution.wat -o $WORK_DIR/solution.wasm"
echo "    3. Test:    wasmtime --invoke roundtrip $WORK_DIR/solution.wasm"
echo "    4. Verify:  bash verify.sh"
