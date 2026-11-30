#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/02-wasm-binary-inspection"
WASM="$WORK_DIR/target.wasm"
SOL="$WORK_DIR/solution.txt"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: WASM Binary Inspection"

[ -f "$WASM" ] || fail "target.wasm not found at $WASM — run setup.sh first"
[ -f "$SOL"  ] || fail "solution.txt not found at $SOL — write your answers there first"

MAGIC_LINE=$(grep "^magic=" "$SOL") || fail "solution.txt must have a line starting with 'magic='"
EXPFN_LINE=$(grep "^exported_functions=" "$SOL") || fail "solution.txt must have a line starting with 'exported_functions='"

MAGIC="${MAGIC_LINE#magic=}"
EXPFN="${EXPFN_LINE#exported_functions=}"

MAGIC=$(echo "$MAGIC" | tr -d '[:space:]' | tr '[:upper:]' '[:lower:]')
EXPFN=$(echo "$EXPFN" | tr -d '[:space:]')

[ "$MAGIC" = "0061736d" ] || fail "magic bytes incorrect: got '$MAGIC', expected '0061736d' (\\x00asm)"

[ -n "$EXPFN" ] || fail "exported_functions is empty"
echo "$EXPFN" | grep -qE '^[0-9]+$' || fail "exported_functions must be a plain integer, got '$EXPFN'"

command -v wasm-objdump >/dev/null 2>&1 || fail "wasm-objdump not found — install WABT: brew install wabt"

ACTUAL_EXPORTS=$(wasm-objdump -x "$WASM" | grep -c "func\[" || true)
if [ "$ACTUAL_EXPORTS" -eq 0 ]; then
  ACTUAL_EXPORTS=$(wasm-objdump -x "$WASM" | grep "Export\[" -A 20 | grep -c "func" || true)
fi

EXPECTED_FUNC_EXPORTS=3
[ "$EXPFN" = "$EXPECTED_FUNC_EXPORTS" ] || fail "exported_functions: got '$EXPFN', expected '$EXPECTED_FUNC_EXPORTS' — check wasm-objdump -x output for Export section"

echo ""
echo "==> Binary inspection complete."
echo "    Magic bytes: 0061736d (\\x00asm) — correct."
echo "    Exported functions: 3 (add, sub, mul) — correct."
echo "    Total exports including memory: 4."
echo ""
echo "KUBE{wasm_magic_0asm_four_exported_funcs}"
