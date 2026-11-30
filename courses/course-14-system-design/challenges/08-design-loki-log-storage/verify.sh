#!/usr/bin/env bash
# Verifier for "Design a Log Store (Loki-style)".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/08-design-loki-log-storage"
FLAG='KUBE{labels_index_logs_not_content}'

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
check_heading "Capacity"
check_heading "Architecture"
check_heading "Label Index"
check_heading "Query Path"
check_heading "Retention"

echo
echo "Checking cardinality discussion..."
if grep -qi 'cardinality' design.md; then
    echo "  ok cardinality problem mentioned"
else
    echo "  x  'cardinality' not mentioned — ## Label Index must explain the cardinality problem"
    pass=false
fi

echo
echo "Checking chunk/object store mention..."
if grep -qiE 'chunk|object.store|object store' design.md; then
    echo "  ok chunk storage / object store mentioned"
else
    echo "  x  neither 'chunk' nor 'object store' found — describe how log data is stored"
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
