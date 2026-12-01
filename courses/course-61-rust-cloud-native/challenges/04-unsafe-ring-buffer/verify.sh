#!/usr/bin/env bash
# Verifier for challenge 04-unsafe-ring-buffer
set -uo pipefail

SLUG="04-unsafe-ring-buffer"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
FLAG='KUBE{unsafe_ring_buffer_miri}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK" ]]           || fail "work directory missing — run setup.sh first"
[[ -f "$WORK/Cargo.toml" ]] || fail "Cargo.toml missing"
[[ -f "$WORK/src/lib.rs" ]] || fail "src/lib.rs missing"

grep -q "todo!" "$WORK/src/lib.rs" && fail "src/lib.rs still contains todo!() — implement push, pop, and Drop"

echo "Running cargo test..."
cd "$WORK"
cargo test 2>&1 | grep -E "(test .* (ok|FAILED)|test result)" || true
cargo test 2>&1 | grep -q "test result: ok" || fail "cargo test failed"

echo
echo "Running cargo miri test (this may take a minute)..."
if ! command -v rustup >/dev/null 2>&1; then
  fail "rustup not found — cannot run miri"
fi

if ! rustup +nightly component list --installed 2>/dev/null | grep -q "miri"; then
  echo "Installing miri component..."
  rustup +nightly component add miri 2>&1 || fail "Could not install miri — run: rustup +nightly component add miri"
fi

cargo +nightly miri test 2>&1 | grep -E "(test .* (ok|FAILED)|error\[|miri|test result)" || true
cargo +nightly miri test 2>&1 | grep -q "test result: ok" || fail "miri test failed — undefined behavior detected"

echo
echo "All tests passed and Miri found no undefined behavior. Submit this flag:"
echo
echo "    $FLAG"