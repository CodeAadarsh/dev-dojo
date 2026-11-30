#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/01-btree-page-split"
ANSWERS="$WORK_DIR/answers.txt"
BTREE="$WORK_DIR/btree.py"

[ -f "$ANSWERS" ] || fail "answers.txt not found at $ANSWERS — write your answers first"
[ -f "$BTREE" ]   || fail "btree.py not found — run setup.sh first"

SPLIT_AT=$(grep '^split_at_insert=' "$ANSWERS" | head -1 | cut -d= -f2 | tr -d '[:space:]')
SPLIT_KEY=$(grep '^split_key=' "$ANSWERS" | head -1 | cut -d= -f2 | tr -d '[:space:]')

[ -n "$SPLIT_AT" ]  || fail "answers.txt missing 'split_at_insert=N' line"
[ -n "$SPLIT_KEY" ] || fail "answers.txt missing 'split_key=K' line"

# Run the simulator and extract the first split from its output
SIM_OUT=$(python3 -I "$BTREE" 2>&1)
FIRST_SPLIT_LINE=$(printf '%s\n' "$SIM_OUT" | grep 'SPLIT at insert' | head -1)

[ -n "$FIRST_SPLIT_LINE" ] || fail "Simulator produced no SPLIT events — check btree.py"

# Extract values from simulator output
SIM_INSERT=$(printf '%s' "$FIRST_SPLIT_LINE" | grep -oE 'insert #[0-9]+' | grep -oE '[0-9]+')
SIM_KEY=$(printf '%s' "$FIRST_SPLIT_LINE" | grep -oE 'promoted key=[0-9]+' | grep -oE '[0-9]+$')

[ "$SPLIT_AT" = "$SIM_INSERT" ] || fail "split_at_insert=$SPLIT_AT is wrong (correct: $SIM_INSERT)"
[ "$SPLIT_KEY" = "$SIM_KEY" ]   || fail "split_key=$SPLIT_KEY is wrong (correct: $SIM_KEY)"

echo 'KUBE{btree_split_at_order_boundary}'
