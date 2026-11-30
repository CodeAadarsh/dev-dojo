#!/usr/bin/env bash
# Verifier for challenge 06-grpc-bidirectional-stream
set -uo pipefail

SLUG="06-grpc-bidirectional-stream"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
FLAG='KUBE{grpc_bidi_stream_done}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK" ]]           || fail "work directory missing — run setup.sh first"
[[ -f "$WORK/Cargo.toml" ]] || fail "Cargo.toml missing"
[[ -f "$WORK/src/lib.rs" ]] || fail "src/lib.rs missing"

grep -q "todo!" "$WORK/src/lib.rs" && fail "src/lib.rs still contains todo!() — implement the count handler"

echo "Running integration test..."
cd "$WORK"
cargo test 2>&1 | grep -E "(test .* (ok|FAILED)|test result|error\[)" || true
cargo test 2>&1 | grep -q "test result: ok" || fail "tests failed"

echo
echo "Integration test passed. Submit this flag:"
echo
echo "    $FLAG"