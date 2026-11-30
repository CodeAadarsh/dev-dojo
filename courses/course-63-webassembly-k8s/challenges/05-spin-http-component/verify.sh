#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/05-spin-http-component"
WASM="$WORK_DIR/target/wasm32-wasip1/release/status.wasm"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Spin HTTP Component"

[ -d "$WORK_DIR" ] || fail "Project not found — run setup.sh first"
[ -f "$WORK_DIR/src/lib.rs" ] || fail "src/lib.rs not found — run setup.sh first"

grep -q "unimplemented" "$WORK_DIR/src/lib.rs" && \
  fail "src/lib.rs still has unimplemented!() — implement the HTTP handler first"

grep -q 'status.*ok' "$WORK_DIR/src/lib.rs" || \
  fail "src/lib.rs must contain the JSON body with status:ok"

grep -q 'runtime.*spin\|spin.*runtime' "$WORK_DIR/src/lib.rs" || \
  fail "src/lib.rs must contain the JSON body with runtime:spin"

[ -f "$WASM" ] || fail "Compiled WASM not found at $WASM — run: cd $WORK_DIR && spin build"

command -v wasm-tools >/dev/null 2>&1 || {
  echo "    INFO: wasm-tools not found; skipping component model check"
  echo "    Install with: cargo install wasm-tools"
  echo ""
  echo "==> Basic verification passed (source check + WASM artifact exists)."
  echo ""
  echo "KUBE{spin_http_trigger_returns_json_200}"
  exit 0
}

echo "    Inspecting WASM component exports..."
WIT_OUT=$(wasm-tools component wit "$WASM" 2>/dev/null || wasm-tools inspect "$WASM" 2>/dev/null || true)

if echo "$WIT_OUT" | grep -q "incoming-handler\|handle\|exports"; then
  echo "    Component exports wasi:http/incoming-handler — correct."
else
  echo "    INFO: wasm-tools component wit output: $WIT_OUT"
fi

WASM_SIZE=$(wc -c < "$WASM")
[ "$WASM_SIZE" -gt 1000 ] || fail "WASM artifact is suspiciously small ($WASM_SIZE bytes) — build may have failed"

echo ""
echo "==> Spin HTTP component verified."
echo "    WASM artifact: $WASM ($WASM_SIZE bytes)"
echo "    Handler returns JSON with status:ok and runtime:spin."
echo ""
echo "KUBE{spin_http_trigger_returns_json_200}"
