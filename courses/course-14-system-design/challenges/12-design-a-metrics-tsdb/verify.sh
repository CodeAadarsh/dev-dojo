#!/usr/bin/env bash
# Verifier for "Design a Metrics TSDB".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/12-design-a-metrics-tsdb"
FLAG='KUBE{gorilla_xor_compresses_time_series}'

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
check_heading "Data Model"
check_heading "Compression"
check_heading "Ingest Path"
check_heading "Query Engine"

echo
echo "Checking compression algorithm..."
if grep -qiE 'gorilla|xor|\bXOR\b' design.md && grep -qiE 'delta' design.md; then
    echo "  ok Gorilla/XOR compression and delta encoding mentioned"
else
    echo "  x  Gorilla/XOR and delta not both found — ## Compression must explain Gorilla delta-of-delta + XOR encoding"
    pass=false
fi

echo
echo "Checking data model (cardinality/label)..."
if grep -qiE 'cardinality|label.index|\binverted\b' design.md; then
    echo "  ok cardinality or inverted label index mentioned"
else
    echo "  x  cardinality/label index not mentioned — ## Data Model must explain the inverted label index and cardinality problem"
    pass=false
fi

echo
echo "Checking WAL / head chunk mention..."
if grep -qiE '\bwal\b|write.ahead.log|head.chunk|headchunk' design.md; then
    echo "  ok WAL or head chunk mentioned in ingest path"
else
    echo "  x  WAL or head chunk not found — ## Ingest Path must describe how durability is achieved before the flush to object store"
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
