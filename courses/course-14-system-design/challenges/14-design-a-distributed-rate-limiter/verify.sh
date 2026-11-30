#!/usr/bin/env bash
# Verifier for "Design a Distributed Rate Limiter".
# Checks design.md for required sections and key design terms.
# Prints the flag only when all checks pass.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/14-design-a-distributed-rate-limiter"
FLAG='KUBE{distributed_limit_trades_accuracy_for_speed}'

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
check_heading "Algorithm Choice"
check_heading "Distribution"
check_heading "Clock Skew"
check_heading "Degradation"

echo
echo "Checking sliding-window algorithm coverage..."
if grep -qiE 'sliding' design.md; then
    echo "  ok sliding-window algorithm mentioned"
else
    echo "  x  'sliding' not found — ## Algorithm Choice must discuss sliding-window-counter or sliding-window-log"
    pass=false
fi

echo
echo "Checking Redis / Lua coordination store..."
if grep -qiE 'redis|lua' design.md; then
    echo "  ok Redis or Lua script mentioned in distribution strategy"
else
    echo "  x  'redis' or 'lua' not found — ## Distribution must explain Redis-based coordination and atomic operations"
    pass=false
fi

echo
echo "Checking clock skew analysis..."
if grep -qiE '\bclock\b|clock.skew|ntp|drift|\bskew\b' design.md; then
    echo "  ok clock, NTP, drift, or skew mentioned"
else
    echo "  x  clock skew not addressed — ## Clock Skew must explain how NTP drift affects fixed-window counters"
    pass=false
fi

echo
echo "Checking degradation policy..."
if grep -qiE 'fail.open|fail.closed|fail open|fail closed|fallback|local.fallback' design.md; then
    echo "  ok fail-open, fail-closed, or fallback policy mentioned"
else
    echo "  x  no degradation policy found — ## Degradation must specify fail-open, fail-closed, or local fallback behavior"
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
