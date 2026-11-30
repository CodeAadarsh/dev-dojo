#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification"
ANSWERS="$WORK_DIR/answers.txt"
DRIVER="$WORK_DIR/lsm_driver.py"

[ -f "$ANSWERS" ] || fail "answers.txt not found at $ANSWERS — run the driver and write your answer"
[ -f "$DRIVER" ]  || fail "lsm_driver.py not found — run setup.sh first"

USER_WA=$(grep '^write_amplification=' "$ANSWERS" | head -1 | cut -d= -f2 | tr -d '[:space:]')
[ -n "$USER_WA" ] || fail "answers.txt missing 'write_amplification=X.Y' line"

# Re-run the driver to get the canonical answer
SIM_OUT=$(python3 -I "$DRIVER" 2>&1)
SIM_WA=$(printf '%s\n' "$SIM_OUT" | grep 'WA=' | grep -oE 'WA=[0-9]+\.[0-9]+' | head -1 | cut -d= -f2)

[ -n "$SIM_WA" ] || fail "Could not parse write_amplification from driver output — check lsm_driver.py"

[ "$USER_WA" = "$SIM_WA" ] || fail "write_amplification=$USER_WA is wrong (simulator measured: $SIM_WA)"

echo 'KUBE{write_amplification_factor_measured}'
