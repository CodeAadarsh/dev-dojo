#!/usr/bin/env bash
# Verifier for "Design a Usage Metering and Billing Pipeline".
# Checks design.md for required sections and key design terms.
# Prints the flag only when all checks pass.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/13-design-sap-metering-pipeline"
FLAG='KUBE{exactly_once_aggregation_bills_right}'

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
check_heading "Ingest Path"
check_heading "Aggregation"
check_heading "Late Events"
check_heading "Billing Correctness"

echo
echo "Checking ingest path uses a queue/stream..."
if grep -qiE 'kafka|queue|stream' design.md; then
    echo "  ok queue/stream technology mentioned (kafka / queue / stream)"
else
    echo "  x  no queue/stream found in ## Ingest Path — must name kafka, a queue, or a stream"
    pass=false
fi

echo
echo "Checking watermark in late events section..."
if grep -qi 'watermark' design.md; then
    echo "  ok watermark mentioned in late events handling"
else
    echo "  x  'watermark' not found — ## Late Events must explain watermark-based event-time windowing"
    pass=false
fi

echo
echo "Checking idempotent aggregation..."
if grep -qiE 'idempotent|idempotency' design.md; then
    echo "  ok idempotent/idempotency mentioned in aggregation or billing correctness"
else
    echo "  x  'idempotent' not found — ## Aggregation or ## Billing Correctness must explain the idempotency mechanism"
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
