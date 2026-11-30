# Design a Chat System (WhatsApp-style)

A mobile engineer files a production bug report: *"Two users in the same 1:1 chat see messages in different orders. Alice sent 'are you free?' then 'let's meet at 3pm'. Bob sees them as 'let's meet at 3pm' then 'are you free?' — in reverse. Both messages have the same millisecond timestamp. The client is using client-side timestamps for ordering."*

This is not an edge case. At network scale, client clocks drift, NTP corrections cause jumps, and two messages sent 50 ms apart can arrive at the server in reverse order due to routing. **Message ordering is not a free property — it must be enforced by the system.** This is one of the core design problems in every real-time messaging system.

## Context

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/11-design-a-chat-system/
└── design.md    # fill every required section
```

## Scale targets

| Metric | Value |
|--------|-------|
| DAU | 100 000 000 |
| Messages sent/day | 5 000 000 000 (WhatsApp's actual number) |
| Concurrent WebSocket connections | 500 000 000 (peak) |
| Average message size | 100 bytes (text) |
| Group chat max members | 1 000 |
| Delivery latency target | ≤ 100 ms P50; ≤ 500 ms P99 |
| Availability | 99.99% |

For your design, target a mid-scale system: 10M DAU, 500M messages/day, 5M concurrent connections.

## Functional Requirements

1. **1:1 messaging** — send and receive text messages between two users.
2. **Group messaging** — up to 1 000 members; message is delivered to all online members.
3. **Message storage** — messages persisted for 90 days.
4. **Online presence** — show online/offline/last-seen per user.
5. **Delivery receipts** — sent (server received), delivered (client received), read (user opened).
6. **Message ordering** — messages in a conversation appear in the same order on all clients.
7. **Offline delivery** — messages delivered when the recipient comes online.

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Delivery latency | ≤ 100 ms P50 (online → online) |
| Message ordering | Total order within a conversation |
| Availability | 99.99% |
| Persistence | Messages durable for 90 days |
| Consistency | Messages must not be lost and must not be duplicated |

## Capacity Estimation

Starting numbers:

| Parameter | Value |
|-----------|-------|
| DAU | 10 000 000 |
| Messages/day | 500 000 000 |
| Avg message size | 100 bytes |
| Peak multiplier | 3× during evening |
| Concurrent WebSocket connections (peak) | 5 000 000 |

Derive: messages/sec (average and peak), storage/year for messages, WebSocket connection overhead (memory per connection), bandwidth for message fan-out.

## Mission

Write `design.md` with all five required sections.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional + capacity derived |
| `## Architecture` | Chat service, connection manager, message store, presence service; data flow |
| `## Message Ordering` | Why client timestamps fail; server-assigned sequence IDs; total order per conversation |
| `## Delivery Guarantees` | Sent / delivered / read receipts; at-least-once delivery; deduplication at receiver |
| `## Presence` | Online/offline status; heartbeat mechanism; fan-out of presence events; privacy controls |

### Key design decisions the verifier checks

Your `## Message Ordering` section must mention **sequence** (or seq_id, sequence_id, or server sequence).

Your `## Delivery Guarantees` section must mention **delivery** AND either **receipt** or **ack**.

Your `## Architecture` section must mention either **websocket** or **long.?poll** (the connection protocol).

## Message ordering — the core problem

Client timestamps cannot be used for ordering because:
1. **Clock drift** — mobile device clocks drift ±100 ms vs NTP. Two messages from the same user 50 ms apart can have swapped client timestamps.
2. **Network reordering** — packet routing means message M1 sent before M2 can arrive at the server after M2.
3. **Multi-device** — a user with two phones both sending messages; each device's clock is independent.

The correct approach: **server-assigned monotonically increasing sequence IDs per conversation**.

```
Client sends: { conversation_id, message_text, client_msg_id (for dedup) }
Server assigns: { seq_id: auto-increment per conversation }
Server stores: { conversation_id, seq_id, sender_id, message_text, timestamp }

Display order = ORDER BY seq_id ASC within a conversation
              (NOT ORDER BY client_timestamp)
```

The `seq_id` is a per-conversation monotone counter. It is assigned inside the same transaction as the message write, so it is both globally unique within the conversation and ordered.

## Connection protocol at scale

5 000 000 concurrent connections × (what overhead?):

| Protocol | Connection memory | Long-lived? | Server push? |
|----------|------------------|-------------|-------------|
| HTTP polling (every 5s) | stateless; no overhead | No | No (pull) |
| HTTP long-polling | 1 thread per connection | Yes | Near-realtime |
| WebSocket | ~50 KB per connection | Yes | Yes (true push) |
| SSE (Server-Sent Events) | ~50 KB, half-duplex | Yes | Yes (server→client only) |

**WebSocket** is the standard for chat: bidirectional, low overhead, standard browser/mobile SDK support. At 5M connections × 50 KB each = 250 GB RAM just for connection state. This is the reason connection management is a dedicated tier (not colocated with business logic).

## Architecture sketch

```
  Mobile/Web Client
       |  WebSocket
       v
  ┌─────────────────────┐
  │  Chat Gateway        │  (stateful — holds WebSocket connections)
  │  (connection tier)   │  Routes by consistent hash on user_id
  └──────────┬──────────┘
             |  gRPC
             v
  ┌──────────────────────────────────────────┐
  │  Chat Service (stateless)                │
  │  - receive message                       │
  │  - assign seq_id (atomic increment)      │
  │  - persist to Cassandra                  │
  │  - fan-out to recipient gateways         │
  └───────────┬──────────────────────────────┘
              |          |
      ┌───────┘          └────────────┐
      v                               v
  ┌───────────┐              ┌─────────────────┐
  │ Cassandra │              │  Presence Store  │
  │ messages  │              │  (Redis)         │
  │ table     │              └─────────────────┘
  └───────────┘
```

## Why delivery receipts are hard

The classic approach: when the client receives a message, send an ACK to the server. The server updates `delivery_status = DELIVERED`. But:

- The client may crash between receiving and ACKing → message received but status stuck at SENT.
- The ACK itself may be lost → message delivered but server doesn't know it.

The correct model (WhatsApp-style):
- **Sent** (single tick): server has persisted the message. This is the server's ACK to the sender.
- **Delivered** (double tick): recipient's device has downloaded the message.
- **Read** (blue ticks): user has opened the conversation (application-level, not network-level).

The delivery receipt is an application-level signal, not a TCP ACK. It requires the client to explicitly send a `{message_id, status: "DELIVERED"}` event to the server when it receives and processes the message.

## Verify

```bash
bash courses/course-14-system-design/challenges/11-design-a-chat-system/verify.sh
```

All five sections + sequence mentioned + delivery/receipt mentioned + websocket/long-poll mentioned → flag printed.
