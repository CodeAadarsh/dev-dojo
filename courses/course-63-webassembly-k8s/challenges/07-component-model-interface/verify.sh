#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/07-component-model-interface"
WASM_DEBUG="$WORK_DIR/target/wasm32-wasip1/debug/greeter.wasm"
WASM_RELEASE="$WORK_DIR/target/wasm32-wasip1/release/greeter.wasm"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Component Model WIT Interface"

[ -d "$WORK_DIR" ] || fail "Project not found — run setup.sh first"
[ -f "$WORK_DIR/wit/world.wit" ] || fail "wit/world.wit not found — run setup.sh first"
[ -f "$WORK_DIR/src/lib.rs"    ] || fail "src/lib.rs not found — run setup.sh first"

grep -q "todo!()\|placeholder\|uncomment" "$WORK_DIR/src/lib.rs" && {
  grep -q "fn greet" "$WORK_DIR/src/lib.rs" || fail "src/lib.rs still has only the placeholder — implement the Guest trait"
}

grep -q "fn greet" "$WORK_DIR/src/lib.rs" || fail "src/lib.rs must implement the greet function"
grep -q "fn greet.many\|fn greet_many" "$WORK_DIR/src/lib.rs" || fail "src/lib.rs must implement the greet-many function (Rust name: greet_many)"
grep -q "Hello" "$WORK_DIR/src/lib.rs" || fail "greet implementation must return a 'Hello, ...' string"

WASM=""
[ -f "$WASM_DEBUG"   ] && WASM="$WASM_DEBUG"
[ -f "$WASM_RELEASE" ] && WASM="$WASM_RELEASE"
[ -n "$WASM" ] || fail "Compiled component not found — run: cd $WORK_DIR && cargo component build"

command -v wasm-tools >/dev/null 2>&1 || fail "wasm-tools not found — install: cargo install wasm-tools"

echo "    Inspecting component WIT exports..."
WIT_OUT=$(wasm-tools component wit "$WASM" 2>&1) || fail "wasm-tools component wit failed — is $WASM a valid component?"

echo "$WIT_OUT" | grep -qi "greeter-api\|greeter_api" || \
  fail "Component does not export 'greeter-api' interface. Got:\n$WIT_OUT"

echo "$WIT_OUT" | grep -qi "greet" || \
  fail "Component WIT output does not mention 'greet'. Got:\n$WIT_OUT"

echo "$WIT_OUT" | grep -qi "greet-many\|greet_many" || \
  fail "Component WIT output does not mention 'greet-many'. Got:\n$WIT_OUT"

echo ""
echo "==> Component model interface verified."
echo "    Component exports: greeter-api with greet and greet-many."
echo "    WIT output:"
echo "$WIT_OUT" | head -20
echo ""
echo "KUBE{wit_component_exports_greet_interface}"
