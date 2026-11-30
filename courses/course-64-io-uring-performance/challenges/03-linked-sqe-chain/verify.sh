#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/io-uring-performance/03-linked-sqe-chain"
FLAG='KUBE{linked_sqes_chain_ops_without_syscalls}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[ -d "$WORK_DIR" ] \
  || fail "Work directory not found: $WORK_DIR — run setup.sh first"

[ -f "$WORK_DIR/main.c" ]   || fail "main.c not found — run setup.sh first"
[ -f "$WORK_DIR/input.txt" ] || fail "input.txt not found — run setup.sh first"

# Build
cd "$WORK_DIR"
make -s 2>&1 || fail "Compilation failed — run 'make' in $WORK_DIR to see errors"
[ -x "$WORK_DIR/solution" ] || fail "Binary 'solution' not found after make"

# Run
OUT=$(cd "$WORK_DIR" && ./solution 2>&1) \
  || fail "Program exited with error. Output: $OUT"

# Check CHAIN_OK in output
echo "$OUT" | grep -qE '^CHAIN_OK: read=[0-9]+ write=[0-9]+$' \
  || fail "Output does not contain 'CHAIN_OK: read=N write=N'. Got: $OUT"

# Check output.txt was created
[ -f "$WORK_DIR/output.txt" ] \
  || fail "output.txt not created — did your program open and write to output.txt?"

[ -s "$WORK_DIR/output.txt" ] \
  || fail "output.txt is empty"

# Check output.txt contains the input content
grep -q "linked sqe chain challenge" "$WORK_DIR/output.txt" \
  || fail "output.txt does not contain expected content — write may not have succeeded"

# Check neither read nor write returned error
READ_RES=$(echo "$OUT" | grep -oE 'read=[0-9]+' | head -1 | cut -d= -f2)
WRITE_RES=$(echo "$OUT" | grep -oE 'write=[0-9]+' | head -1 | cut -d= -f2)
[ "${READ_RES:-0}" -gt 0 ]  || fail "Read returned 0 or error (read=$READ_RES)"
[ "${WRITE_RES:-0}" -gt 0 ] || fail "Write returned 0 or error (write=$WRITE_RES)"

echo "ok build succeeded"
echo "ok output: $OUT"
echo "ok output.txt exists and contains expected content"
echo "ok read=$READ_RES write=$WRITE_RES both > 0"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
