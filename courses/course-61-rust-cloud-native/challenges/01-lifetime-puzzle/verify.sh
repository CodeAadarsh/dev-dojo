#!/usr/bin/env bash
# Verifier for challenge 01-lifetime-puzzle
set -uo pipefail

SLUG="01-lifetime-puzzle"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
FLAG='KUBE{lifetime_puzzle_solved}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK" ]]           || fail "work directory missing — run setup.sh first"
[[ -f "$WORK/Cargo.toml" ]] || fail "Cargo.toml missing — run setup.sh first"
[[ -f "$WORK/src/lib.rs" ]] || fail "src/lib.rs missing — run setup.sh first"

# Verify the solution does not cheat by cloning or converting to owned Strings
if grep -qE "(\.clone\(\)|String::from|\.to_string\(\)|\.to_owned\(\))" "$WORK/src/lib.rs"; then
  fail "Solution must not use clone/to_string/to_owned to work around lifetimes"
fi

echo "Building..."
cd "$WORK"
cargo build 2>&1 || fail "cargo build failed — fix the lifetime annotations"

echo "Running tests..."
cargo test 2>&1 | grep -E "(test .* (ok|FAILED)|test result)" || true
cargo test 2>&1 | grep -q "test result: ok" || fail "tests failed — check cargo test output"

echo
echo "All tests passed. Submit this flag:"
echo
echo "    $FLAG"