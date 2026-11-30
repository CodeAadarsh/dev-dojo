#!/usr/bin/env bash
# Verifier for challenge 03-custom-error-types
set -uo pipefail

SLUG="03-custom-error-types"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
FLAG='KUBE{custom_error_unified}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK" ]]           || fail "work directory missing — run setup.sh first"
[[ -f "$WORK/Cargo.toml" ]] || fail "Cargo.toml missing"
[[ -f "$WORK/src/lib.rs" ]] || fail "src/lib.rs missing"

grep -q "todo!()" "$WORK/src/lib.rs" && fail "src/lib.rs still contains todo!() — implement all TODOs"

echo "Running tests..."
cd "$WORK"
cargo test 2>&1 | grep -E "(test .* (ok|FAILED)|test result)" || true
cargo test 2>&1 | grep -q "test result: ok" || fail "tests failed"

echo
echo "All tests passed. Submit this flag:"
echo
echo "    $FLAG"