#!/usr/bin/env bash
# Verifier for "Design a Payment Ledger".
# Checks design.md for required sections and key design terms.
# Prints the flag only when all checks pass.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/07-design-a-payment-ledger"
FLAG='KUBE{double_entry_never_loses_money}'

fail() { echo "x  $1"; exit 1; }

[ -d "$WORK" ]           || fail "work directory missing — run setup.sh first"
[ -f "$WORK/design.md" ] || fail "design.md not found in $WORK — run setup.sh first"

cd "$WORK"

pass=true

check_heading() {
    local heading="$1"
    if grep -qi "^## ${heading}" design.md; then
        echo "  ok section '## ${heading}' found"
    else
        echo "  x  section '## ${heading}' missing (must be a level-2 markdown heading)"
        pass=false
    fi
}

echo "Checking required sections..."
check_heading "Requirements"
check_heading "Capacity"
check_heading "API"
check_heading "Data Model"
check_heading "Idempotency"
check_heading "Reconciliation"

echo
echo "Checking idempotency mechanism..."
if grep -qiE 'outbox|unique_constraint|optimistic_lock|optimistic lock|unique constraint' design.md; then
    echo "  ok idempotency mechanism named (outbox / unique_constraint / optimistic_lock)"
else
    echo "  x  no idempotency mechanism found — in '## Idempotency' name one of: outbox, unique_constraint, optimistic_lock"
    pass=false
fi

echo
echo "Checking double-entry accounting terms..."
if grep -qiE 'double.entry|double_entry' design.md; then
    echo "  ok double-entry accounting mentioned"
else
    echo "  x  'double entry' not mentioned — your data model must describe a double-entry ledger"
    pass=false
fi

if grep -qi 'paise' design.md; then
    echo "  ok paise (INR sub-unit) mentioned in data model"
else
    echo "  x  'paise' not mentioned — amounts must be stored as int64 paise, never float"
    pass=false
fi

echo

if [ "$pass" = "true" ]; then
    echo "Design document passes all checks. Submit this flag in the platform:"
    echo
    echo "    $FLAG"
else
    fail "design.md is incomplete — fix the missing items above and retry"
fi
