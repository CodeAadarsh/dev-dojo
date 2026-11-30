# Solution — Design a Chat System (WhatsApp-style)

The flag is `KUBE{message_ordering_needs_server_seq_id}`.

---

## Capacity (derived)

```
DAU                     = 10 000 000
Messages/day            = 500 000 000
Messages/sec (avg)      = 500 000 000 / 86 400 = 5 787 msg/sec
Peak (3×)               = 17 361 msg/sec

Storage/year (messages):
  500 000 000 msg/day × 100 bytes = 50 GB/day raw
  × 365 days = 18 TB/year (before replication)
  Cassandra RF=3: 54 TB/year total raw storage

WebSocket connection overhead:
  5 000 000 concurrent connections × 50 KB each = 250 GB RAM
  → Dedicated connection gateway tier (not colocated with chat service)
  → 10 gateway nodes × 25 GB RAM each = 250 GB total

Presence heartbeats:
  5 000 000 online users × (1 heartbeat / 30 sec) = 166 667 Redis writes/sec
  → Redis cluster with write sharding; each key is last_seen:{user_id}
```

---

## Architecture

```
  Client A (Alice)                    Client B (Bob)
       |                                    ^
       | WebSocket (persistent)             | WebSocket push
       v                                    |
  ┌──────────────────────┐         ┌──────────────────────┐
  │  Chat Gateway A       │──gRPC──│  Chat Gateway B       │
  │  (holds Alice's conn) │        │  (holds Bob's conn)   │
  └────────────┬─────────┘         └──────────────────────┘
               |  gRPC (find Bob's gateway from Connection Registry)
               v
  ┌──────────────────────────────────────────┐
  │  Chat Service (stateless)                │
  │  1. Validate message                     │
  │  2. Assign seq_id (atomic per convo)     │
  │  3. Persist to Cassandra                 │
  │  4. Look up Bob's gateway (Redis)        │
  │  5. Push to Bob's gateway via gRPC       │
  │  6. Return "sent" ACK to Alice           │
  └──────────────────────────────────────────┘
              |               |
      ┌───────┘               └────────────────────┐
      v                                             v
  ┌───────────────────────────────┐       ┌─────────────────┐
  │ Cassandra: messages table     │       │ Redis           │
  │ partition_key: convo_id       │       │ presence:{uid}  │
  │ clustering: seq_id DESC       │       │ gateway:{uid}   │
  └───────────────────────────────┘       └─────────────────┘
              |
              v (offline delivery)
  ┌──────────────────────────┐
  │  Notification Service    │  → APNs / FCM push to wake up app
  └──────────────────────────┘
```

**Connection Registry (Redis):** When Alice's WebSocket connects to Gateway A, Gateway A registers `gateway:{alice_id} = "gateway-a-hostname"` in Redis. When the Chat Service needs to push to Alice, it looks up which gateway node holds her connection.

**Consistent hash routing:** New WebSocket connections are assigned to gateway nodes by consistent hash on `user_id`. This ensures that if Alice has two devices, both tend to land on the same gateway (reducing cross-node gRPC calls). It also allows graceful shutdown: a gateway node can drain connections over 5 minutes without a thundering herd on the remaining nodes.

---

## Message Ordering

### Why client timestamps fail

```
Alice's phone clock (UTC):   10:00:00.000
Bob's phone clock (UTC):     09:59:59.950  (50ms behind, NTP drift)

Alice sends: "are you free?"  → client_ts = 10:00:00.000
Alice sends: "let's meet"    → client_ts = 10:00:00.050

Network: "let's meet" (smaller payload) arrives at server first.
Server sees: ts=10:00:00.050 arrives, then ts=10:00:00.000 arrives.
If ordering by client_ts: Bob sees "let's meet" then "are you free?" ← WRONG.
```

### Server-assigned seq_id

```sql
CREATE TABLE messages (
    conversation_id  UUID,
    seq_id           BIGINT,   -- assigned by server, monotone per conversation
    sender_id        UUID,
    message_text     TEXT,
    client_msg_id    UUID,     -- idempotency: client's local ID for deduplication
    created_at       TIMESTAMPTZ,
    PRIMARY KEY (conversation_id, seq_id)
) WITH CLUSTERING ORDER BY (seq_id ASC);
```

The `seq_id` is assigned using a **per-conversation atomic counter** in Redis:
```
seq_id = INCR seq:{conversation_id}
```

This `INCR` is atomic. Within the same millisecond, two concurrent messages in the same conversation get `seq_id = N` and `seq_id = N+1`. They are unambiguously ordered regardless of client timestamps.

**Client display:** Always `ORDER BY seq_id ASC`. Never use client timestamps for ordering.

### Resync after reconnect

When a client reconnects, it sends its last-seen `seq_id` to the server:
```
GET /conversations/{convo_id}/messages?after_seq_id=1234
→ returns messages with seq_id > 1234, ordered by seq_id
```

This covers both missed messages (offline delivery) and in-order resync.

---

## Delivery Guarantees

### At-least-once delivery

The Chat Service guarantees at-least-once delivery through:
1. **Persistent storage:** message is written to Cassandra before the "sent" ACK is returned to Alice. Even if Bob's gateway crashes immediately after, the message is durable.
2. **Offline delivery queue:** if Bob is offline, the Chat Service writes the message to Cassandra and sends a push notification (APNs/FCM). When Bob comes online, his client fetches missed messages.
3. **Retry with backoff:** if the gateway push fails (Bob's WebSocket dropped), the Chat Service retries delivery up to 3× with exponential backoff before marking for offline delivery.

### Three delivery states

```
Alice sends message
  → Chat Service persists + returns "sent" ACK to Alice
  → Alice UI shows: single tick (sent)

Bob's client receives message via WebSocket
  → Bob's client sends: { type: "DELIVERY_ACK", message_id: X, status: "DELIVERED" }
  → Server updates delivery_status = DELIVERED
  → Alice UI shows: double tick (delivered)

Bob opens the conversation
  → Bob's client sends: { type: "READ_ACK", conversation_id: Y, up_to_seq_id: Z }
  → Server updates delivery_status = READ for all messages ≤ Z
  → Alice UI shows: blue ticks (read)
```

### Deduplication (sender side)

Alice's client generates a `client_msg_id` (UUID v4) for each message before sending. If the WebSocket drops mid-send, Alice's client retries with the same `client_msg_id`. The server checks:
```sql
INSERT INTO messages (conversation_id, seq_id, sender_id, message_text, client_msg_id, ...)
ON CONFLICT (conversation_id, client_msg_id) DO NOTHING
RETURNING seq_id
```
If the conflict fires (message already stored), the server returns the existing seq_id. No duplicate message is created.

---

## Presence

### Heartbeat mechanism

Client sends a ping every 30 seconds while the app is in the foreground:
```
Client → Server: { type: "PING", user_id: alice }
Server: HSET presence:alice last_seen <unix_timestamp>; EXPIRE presence:alice 90
Server → Client: { type: "PONG" }
```

If no ping in 90 seconds: the key expires in Redis. `last_seen` is nil → user is OFFLINE.

### Online threshold

```python
def is_online(user_id):
    last_seen = redis.hget(f"presence:{user_id}", "last_seen")
    if last_seen is None:
        return False
    return (time.time() - float(last_seen)) < 60  # online = last heartbeat < 60s ago
```

### Fan-out of presence events

When Alice comes online (first heartbeat after OFFLINE period):
1. Chat Service publishes `presence.online` event to Kafka.
2. Presence fan-out worker looks up Alice's contacts.
3. For each online contact, pushes `{user_id: alice, status: ONLINE}` via their gateway WebSocket.

This fan-out is bounded by Alice's contact list (typically < 500), not her total follower count — unlike social feeds, chat presence is a contact graph, not a follower graph.

### Privacy

Users can disable last-seen visibility. If `show_last_seen = false`, the server never includes `last_seen` in fan-out events. Alice's contacts see "last seen: hidden."

### Scale

5M online users × (1/30 Hz) = 166 667 presence writes/sec. Redis cluster can handle 500K+ writes/sec. This is not the bottleneck. The fan-out of presence events is bounded: average 300 contacts per user, only a fraction are online at any moment → ~50 fan-out events per presence change.

---

## Failure modes

| Scenario | Effect | Fix |
|----------|--------|-----|
| Gateway node crash | Active connections dropped; clients reconnect | WebSocket clients auto-reconnect with backoff; messages not lost (in Cassandra) |
| Cassandra node down (RF=3) | Write succeeds if 2 of 3 replicas available (quorum) | Cassandra QUORUM writes + reads |
| Redis INCR for seq_id fails | Cannot assign seq_id; message write fails | Retry; if Redis down, fail the message send with "service unavailable" |
| Group chat fan-out (1000 members) | 1000 gateway lookups + pushes per message | Async fan-out via Kafka; bounded latency for each recipient independently |

---

## What a staff engineer pushes back on

1. **"Can't we just order by created_at in Cassandra?"** — No. `created_at` is the server receive time, not a monotone counter. Two concurrent requests processed by two Chat Service instances at the same millisecond get the same `created_at`. Cassandra's clustering key requires uniqueness within a partition. Use `seq_id` from the atomic Redis INCR.

2. **"Why Cassandra for message storage?"** — Messages have a natural time-series access pattern: `SELECT WHERE conversation_id = X ORDER BY seq_id DESC LIMIT 20`. Cassandra's partition-by-conversation + clustering-by-seq_id makes this O(page_size) with no secondary indexes. PostgreSQL with a composite index can do this, but at 17 K writes/sec with Cassandra's RF=3, you need 51K DB writes/sec sustained — Cassandra handles this natively.

3. **"WhatsApp is end-to-end encrypted — doesn't that change everything?"** — The transport and storage architecture is the same. E2E encryption means the server stores ciphertext, not plaintext. The `seq_id` and delivery receipts still live server-side (they are metadata, not content). The key exchange (Signal Protocol, Double Ratchet) happens client-to-client using the server only as a relay for public keys.
