#!/usr/bin/env bash
# Plants the "Design a Chat System" starter into the work directory.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/11-design-a-chat-system"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Chat System Design (WhatsApp-style)

<!--
  verify.sh checks:
    1. All five ## headings are present
    2. ## Message Ordering mentions: sequence (or seq_id, server sequence)
    3. ## Delivery Guarantees mentions: delivery AND (receipt OR ack)
    4. ## Architecture mentions: websocket OR long-poll
-->

## Requirements

<!-- Functional: 1:1 messaging, group chat (1 000 members), storage 90 days,
     online presence, delivery receipts (sent/delivered/read), message ordering, offline delivery.
     Non-functional: 100ms P50 delivery, 99.99% availability, no message loss.
     Capacity: 10M DAU, 500M msg/day → derive msg/sec, storage/year, WebSocket overhead. -->

## Architecture

<!-- Tiers: WebSocket gateway (stateful, connection tier), chat service (stateless, business logic),
     message store (Cassandra), presence store (Redis), notification service (push for offline).
     Data flow: sender → gateway → chat service → persist + fan-out → recipient gateway → WebSocket push.
     Why consistent hash routing between gateways? -->

## Message Ordering

<!-- Why client timestamps fail: clock drift, network reordering, multi-device.
     Server-assigned sequence IDs: auto-increment per conversation (seq_id).
     How seq_id is assigned atomically in the same transaction as the message write.
     Display order = ORDER BY seq_id ASC, not by client timestamp.
     What happens when a client reconnects and missed messages — how does it resync? -->

## Delivery Guarantees

<!-- Three levels: sent (server ACK to sender), delivered (client ACK to server), read (UI event).
     At-least-once delivery: how are undelivered messages stored and retried?
     Offline delivery: messages stored in Cassandra; push notification wakes up the app;
     app connects and pulls unread messages.
     Deduplication: client_msg_id on the sender side prevents duplicate sends.
     Receipt flow: client sends {message_id, status: DELIVERED} → server updates delivery_status. -->

## Presence

<!-- Heartbeat: client sends a ping every 30s; server updates last_seen in Redis.
     Online threshold: last heartbeat < 60s ago.
     Fan-out of presence events: when Alice comes online, her contacts get an online event.
     Privacy: last_seen can be hidden; then never fan out.
     Scale: 5M online users × heartbeats every 30s = 166 666 Redis writes/sec — is this OK? -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections:"
echo "    ## Requirements"
echo "    ## Architecture       (must mention: websocket or long-poll)"
echo "    ## Message Ordering   (must mention: sequence / seq_id)"
echo "    ## Delivery Guarantees (must mention: delivery AND receipt/ack)"
echo "    ## Presence"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/11-design-a-chat-system/verify.sh"
