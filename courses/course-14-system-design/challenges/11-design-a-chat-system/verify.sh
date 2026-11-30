#!/usr/bin/env bash
# Verifier for "Design a Chat System".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/11-design-a-chat-system"
FLAG='KUBE{message_ordering_needs_server_seq_id}'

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
check_heading "Message Ordering"
check_heading "Delivery Guarantees"
check_heading "Presence"

echo
echo "Checking connection protocol..."
if grep -qiE 'websocket|web.socket|long.?poll' design.md; then
    echo "  ok WebSocket or long-polling mentioned"
else
    echo "  x  no connection protocol found — ## Architecture must mention WebSocket or long-polling"
    pass=false
fi

echo
echo "Checking server-assigned sequence IDs..."
if grep -qiE 'seq.?id|sequence.id|sequence|server.sequence|server.assign' design.md; then
    echo "  ok server-assigned sequence IDs mentioned"
else
    echo "  x  no sequence ID discussion — ## Message Ordering must explain server-assigned seq_id"
    pass=false
fi

echo
echo "Checking delivery receipt mechanism..."
if grep -qiE 'deliver' design.md && grep -qiE 'receipt|ack|\back\b' design.md; then
    echo "  ok delivery + receipt/ack mechanism mentioned"
else
    echo "  x  delivery receipt mechanism not found — ## Delivery Guarantees must explain sent/delivered/read receipts"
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
