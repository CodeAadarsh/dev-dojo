#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/03-wasi-file-read"
OUTPUT="$WORK_DIR/output.txt"
SECRET="$WORK_DIR/data/secret.txt"
fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: WASI File Read"

[ -d "$WORK_DIR" ]    || fail "Work dir not found — run setup.sh first"
[ -f "$SECRET" ]      || fail "data/secret.txt not found — run setup.sh first"
[ -f "$OUTPUT" ]      || fail "output.txt not found at $OUTPUT — run the WASM binary and redirect stdout to output.txt"
[ -s "$OUTPUT" ]      || fail "output.txt is empty — the binary produced no output; check your --dir flag"

EXPECTED=$(cat "$SECRET" | tr -d '[:space:]')
ACTUAL=$(cat "$OUTPUT"   | tr -d '[:space:]')

[ "$ACTUAL" = "$EXPECTED" ] || fail "output.txt content mismatch.
  Expected: '$EXPECTED'
  Got:      '$ACTUAL'
  Check that you mapped the data directory correctly with --dir"

echo ""
echo "==> WASI file read verified."
echo "    The preopened directory capability allowed the module to read secret.txt."
echo "    Without --dir, the module would have received EBADF and exited non-zero."
echo ""
echo "KUBE{wasi_cap_model_reads_preopened_dir}"
