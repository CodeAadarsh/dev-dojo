#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/05-rocksdb-compaction-tuning"
TUNABLE="$WORK_DIR/lsm_tunable.py"
ANSWERS="$WORK_DIR/answers.txt"

[ -f "$TUNABLE" ] || fail "lsm_tunable.py not found — run setup.sh first"
[ -f "$ANSWERS" ] || fail "answers.txt not found — run the simulator until SA < 1.5, then write answers.txt"

USER_SA=$(grep '^space_amplification=' "$ANSWERS" | head -1 | cut -d= -f2 | tr -d '[:space:]')
[ -n "$USER_SA" ] || fail "answers.txt missing 'space_amplification=X.XX' line"

SIM_OUT=$(python3 -I "$TUNABLE" 2>&1)
SIM_SA=$(printf '%s\n' "$SIM_OUT" | grep '^peak_space_amplification' | head -1 | cut -d= -f2 | tr -d '[:space:]')

[ -n "$SIM_SA" ] || fail "Could not parse space_amplification from simulator output"
[ "$USER_SA" = "$SIM_SA" ] || fail "space_amplification=$USER_SA does not match simulator output ($SIM_SA) — re-run the simulator and copy the printed value"

# Check SA < 1.5 using integer comparison (multiply by 100 to avoid float arithmetic)
SA_INT=$(printf '%s' "$SIM_SA" | awk '{printf "%d", $1 * 100}')
[ "$SA_INT" -lt 150 ] || fail "space_amplification=$SIM_SA is not < 1.5 — keep tuning the CONFIG in lsm_tunable.py"

echo 'KUBE{space_amplification_below_threshold}'
