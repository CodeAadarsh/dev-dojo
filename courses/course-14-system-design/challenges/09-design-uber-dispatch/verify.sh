#!/usr/bin/env bash
# Verifier for "Design Uber Dispatch".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/09-design-uber-dispatch"
FLAG='KUBE{s2_cells_make_geo_fast}'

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
check_heading "Geospatial Index"
check_heading "Dispatch Loop"
check_heading "Surge Pricing"
check_heading "Driver State"

echo
echo "Checking geospatial indexing scheme..."
if grep -qiE 'geohash|s2 cell|s2cell|h3 cell|h3cell|\bS2\b|\bH3\b' design.md; then
    echo "  ok geospatial indexing scheme mentioned (geohash / S2 / H3)"
else
    echo "  x  no geospatial scheme found — ## Geospatial Index must name geohash, S2, or H3"
    pass=false
fi

echo
echo "Checking driver state consistency discussion..."
if grep -qiE 'consistency|consistent|concurrent|double.offer|nx|set.if' design.md; then
    echo "  ok driver state consistency discussed"
else
    echo "  x  no consistency discussion found — ## Driver State must address the double-offer problem"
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
