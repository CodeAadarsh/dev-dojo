#!/usr/bin/env bash
# Verifier for "Design a Social News Feed".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/10-design-a-news-feed"
FLAG='KUBE{hybrid_fanout_tames_celebrities}'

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
        echo "  x  section '## ${heading}' missing"
        pass=false
    fi
}

echo "Checking required sections..."
check_heading "Requirements"
check_heading "Architecture"
check_heading "Feed Generation"
check_heading "Celebrity Problem"
check_heading "Pagination"

echo
echo "Checking fanout mention in Feed Generation..."
if grep -qiE 'fan.?out|fanout' design.md; then
    echo "  ok fanout strategy mentioned"
else
    echo "  x  'fanout' not mentioned — ## Feed Generation must explain fan-out-on-write and fan-out-on-read"
    pass=false
fi

echo
echo "Checking celebrity hybrid solution..."
if grep -qiE 'celebrity|influencer' design.md && grep -qiE 'hybrid|fan.?out.on.read' design.md; then
    echo "  ok celebrity problem + hybrid/pull solution mentioned"
else
    echo "  x  celebrity problem or hybrid solution not found — ## Celebrity Problem must name the hybrid approach"
    pass=false
fi

echo
echo "Checking cursor pagination..."
if grep -qi 'cursor' design.md; then
    echo "  ok cursor-based pagination mentioned"
else
    echo "  x  'cursor' not mentioned — ## Pagination must explain cursor-based pagination"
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
