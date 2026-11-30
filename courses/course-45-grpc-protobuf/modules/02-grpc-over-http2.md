# gRPC Over HTTP/2

> Dropbox migrated its internal RPC infrastructure from a bespoke HTTP/JSON system to gRPC and reported a 70% reduction in CPU overhead for serialization and an order-of-magnitude reduction in connection count. The key was not just protobuf — it was HTTP/2 multiplexing. Under HTTP/1.1, each concurrent RPC needed its own TCP connection. With HTTP/2, thousands of concurrent RPCs run over a single connection, each on its own stream.

Understanding how gRPC maps onto HTTP/2 is essential for diagnosing latency issues, understanding flow control limits, and knowing why service mesh proxies need special configuration to load-balance gRPC correctly.

---

## 1. HTTP/2 Primitives

HTTP/2 runs over a single TCP connection and multiplexes multiple requests/responses as **streams**. The core constructs:

**Frame**: the smallest unit of communication. Each frame has an 8-byte header:
```
 ┌──────────────────────────────────────┐
 │  Length (24 bits) │ Type (8 bits)    │
 │  Flags  (8 bits)  │ Stream ID (31b)  │
 └──────────────────────────────────────┘
  followed by <Length> bytes of payload
```

**Stream**: a bidirectional sequence of frames within a connection, identified by a stream ID (odd numbers for client-initiated, even for server-initiated). Each HTTP/2 request+response lives on one stream.

**HPACK**: header compression that uses a shared table (static + dynamic) of name-value pairs. After the first request, repeated header names like `:method`, `content-type`, and `grpc-timeout` are referenced by index (1 byte each) rather than sent as full strings.

**Flow control**: each stream has a window size that limits how much data can be in-flight without acknowledgement. When the window is full, `DATA` frames block until a `WINDOW_UPDATE` frame grants more credit. This applies at both the stream level and the connection level.

---

## 2. How gRPC Maps RPCs to HTTP/2 Streams

Each gRPC RPC call is an HTTP/2 stream. The mapping:

```
gRPC Call                     HTTP/2 Wire
─────────────────────         ──────────────────────────────────
Client sends request  →       Client sends HEADERS + DATA frames
Server sends response →       Server sends DATA + HEADERS(trailers) frames
```

The full sequence for a unary RPC:

```
ASCII: Unary gRPC over HTTP/2

Client                                              Server
  │                                                  │
  │── HEADERS (stream 1) ──────────────────────────> │
  │   :method: POST                                  │
  │   :scheme: http                                  │
  │   :path: /echo.v1.EchoService/Echo               │
  │   :authority: localhost:9090                     │
  │   content-type: application/grpc                 │
  │   grpc-timeout: 5000000u   (5 seconds in µs)     │
  │   te: trailers                                   │
  │                                                  │
  │── DATA (stream 1) ─────────────────────────────> │
  │   [5-byte length prefix][protobuf body]          │
  │   byte 0: 0x00 (not compressed)                  │
  │   bytes 1-4: 0x00 0x00 0x00 0x05 (body=5 bytes)  │
  │   bytes 5+: <EchoRequest proto bytes>            │
  │                                                  │
  │                        <──── DATA (stream 1) ────│
  │                              [5-byte prefix]     │
  │                              [EchoResponse proto]│
  │                                                  │
  │                        <──── HEADERS (trailers) ─│
  │                              grpc-status: 0      │
  │                              grpc-message:       │
  │                              END_STREAM flag set │
  └──────────────────────────────────────────────────┘
```

---

## 3. The gRPC-Specific Headers

gRPC uses standard HTTP/2 headers with specific requirements:

| Header | Value | Notes |
|---|---|---|
| `:method` | `POST` | Always POST, even for read operations |
| `:path` | `/package.Service/Method` | Full qualified method path |
| `:scheme` | `http` or `https` | `http` for h2c (cleartext), `https` for TLS |
| `content-type` | `application/grpc` | Must be exactly this or `application/grpc+proto` |
| `te` | `trailers` | Required to announce trailer support |
| `grpc-timeout` | `100m` / `5000000u` | Optional; units: H/M/S/m/u/n (hours to nanoseconds) |
| `grpc-encoding` | `gzip` | Optional; enables message compression |
| `authorization` | `Bearer <token>` | Optional; auth token |

**The 5-byte length prefix** before every gRPC message:
```
byte 0:    compression flag (0 = not compressed, 1 = compressed with grpc-encoding)
bytes 1-4: 32-bit big-endian length of the protobuf body
bytes 5+:  protobuf-encoded message body
```

This framing allows gRPC to send multiple messages on a single HTTP/2 stream (streaming RPCs) — each message is length-prefixed so the receiver knows where one ends and the next begins.

---

## 4. gRPC Status Codes and Trailers

gRPC status is communicated via HTTP/2 **trailers** — headers that arrive after the response body. The two critical trailers:

- `grpc-status`: integer code (0 = OK, see table below)
- `grpc-message`: percent-encoded human-readable error description (optional)

**The 16 canonical gRPC status codes:**

| Code | Integer | Meaning | Typical cause |
|---|---|---|---|
| OK | 0 | Success | — |
| CANCELLED | 1 | Operation cancelled by caller | Client cancelled; deadline reached at client |
| UNKNOWN | 2 | Unknown error | Unclassified server error |
| INVALID_ARGUMENT | 3 | Bad request data | Missing required field, out-of-range value |
| DEADLINE_EXCEEDED | 4 | Deadline expired | Operation took too long |
| NOT_FOUND | 5 | Resource not found | Record not in DB |
| ALREADY_EXISTS | 6 | Resource already exists | Duplicate creation |
| PERMISSION_DENIED | 7 | Caller lacks permission | Authorization failure |
| RESOURCE_EXHAUSTED | 8 | Quota exceeded | Rate limit hit |
| FAILED_PRECONDITION | 9 | System not in required state | Precondition not met |
| ABORTED | 10 | Concurrency conflict | Optimistic locking failure |
| OUT_OF_RANGE | 11 | Value out of valid range | End of iteration |
| UNIMPLEMENTED | 12 | Method not implemented | Unknown method on server |
| INTERNAL | 13 | Internal server error | Unexpected server bug |
| UNAVAILABLE | 14 | Server temporarily unavailable | Service overloaded; retryable |
| DATA_LOSS | 15 | Unrecoverable data corruption | Disk error |
| UNAUTHENTICATED | 16 | No valid credentials | Missing auth token |

**Trailers-only response**: if a server rejects a request immediately (before sending any DATA frames), it can send a single HEADERS frame with both the response headers AND trailers (including `grpc-status`) with the `END_STREAM` flag. This saves a round trip.

---

## 5. HTTP/2 Multiplexing and Head-of-Line Blocking

Under HTTP/1.1, each in-flight RPC needs its own TCP connection. With 100 concurrent RPCs, you have 100 TCP connections, 100 TLS handshakes, and 100 connections competing for bandwidth.

```
HTTP/1.1: 3 concurrent RPCs = 3 TCP connections
  ┌─── TCP conn 1 ─────────────────────────────────┐
  │  RPC-A (sequential, full utilization)           │
  └────────────────────────────────────────────────┘
  ┌─── TCP conn 2 ─────────────────────────────────┐
  │  RPC-B (sequential, full utilization)           │
  └────────────────────────────────────────────────┘
  ┌─── TCP conn 3 ─────────────────────────────────┐
  │  RPC-C (sequential, full utilization)           │
  └────────────────────────────────────────────────┘

HTTP/2: 3 concurrent RPCs = 1 TCP connection
  ┌─── TCP conn ───────────────────────────────────┐
  │  Stream 1: RPC-A ──────────────────────────    │
  │  Stream 3: RPC-B  ───────────────────────────  │
  │  Stream 5: RPC-C   ──────────────────────────  │
  │  (all interleaved at the frame level)          │
  └────────────────────────────────────────────────┘
```

**Head-of-line blocking at TCP level**: HTTP/2 multiplexing eliminates HTTP-level head-of-line blocking, but TCP-level HOL blocking remains. If one TCP packet is lost, all streams stall until retransmission. HTTP/3 (QUIC) solves this by running each stream over its own QUIC stream with independent loss recovery.

For gRPC, HTTP/2 multiplexing means:
- Fewer TCP connections → less memory, fewer file descriptors, less TLS overhead
- Higher throughput per connection → gRPC channels saturate the TCP link, not the connection count
- Watch for TCP HOL blocking on lossy links; consider HTTP/3 gRPC for geographically distributed services

---

## 6. h2c vs TLS (h2)

**h2** (HTTP/2 over TLS): standard for internet-facing services. The TLS ALPN negotiation advertises `h2` and the connection upgrades to HTTP/2 after the TLS handshake.

**h2c** (HTTP/2 Cleartext): HTTP/2 without TLS. Used inside a service mesh (Istio, Linkerd) where the sidecar proxy handles TLS termination. The application communicates over h2c to the sidecar; the sidecar establishes mTLS between pods.

```go
import "google.golang.org/grpc/credentials/insecure"

// h2c: cleartext HTTP/2 (use inside a service mesh or for local development)
conn, err := grpc.NewClient("localhost:9090",
    grpc.WithTransportCredentials(insecure.NewCredentials()),
)

// h2 (TLS): use for internet-facing or non-mesh services
import "google.golang.org/grpc/credentials"
creds, err := credentials.NewClientTLSFromFile("ca.crt", "")
conn, err = grpc.NewClient("api.example.com:9090",
    grpc.WithTransportCredentials(creds),
)
```

**In Kubernetes with Istio**: set `appProtocol: grpc` on the Service port and use `insecure.NewCredentials()` in your Go code. The Istio sidecar intercepts the h2c traffic and applies mTLS transparently between pods.

---

## 7. HTTP/2 Flow Control and gRPC Backpressure

Each HTTP/2 stream has two independent flow control windows:
- **Stream-level window**: limits bytes for that specific stream
- **Connection-level window**: limits bytes across all streams on the connection

The default window size is 65,535 bytes (64 KiB). For streaming RPCs with large messages, this window fills quickly. When full, `DATA` frames block until the receiver sends `WINDOW_UPDATE` to grant more credit.

```go
// Server: increase the initial window size for streaming RPCs
srv := grpc.NewServer(
    grpc.InitialWindowSize(1 << 20),     // 1 MiB per stream
    grpc.InitialConnWindowSize(1 << 23), // 8 MiB per connection
)

// Client: same settings
conn, _ := grpc.NewClient(addr,
    grpc.WithInitialWindowSize(1 << 20),
    grpc.WithInitialConnWindowSize(1 << 23),
    grpc.WithTransportCredentials(insecure.NewCredentials()),
)
```

**When to increase window size**: if `Send()` in a streaming handler blocks frequently and you observe flow control stalls in channelz, increase the window. High-throughput data pipelines (ML training data, log streaming) often need 1–8 MiB windows.

---

## 8. The gRPC Channel State Machine

A gRPC `ClientConn` manages a set of subchannels. Each subchannel transitions through states:

```
  IDLE ──dial──> CONNECTING ──success──> READY
                     │                     │
                   failure               failure/timeout
                     │                     │
                     └────────> TRANSIENT_FAILURE
                                     │
                              backoff expiry
                                     │
                               CONNECTING
                                     │
                     all subchannels gone
                                     ▼
                                 SHUTDOWN
```

- **IDLE**: no active RPCs, no connection. The first RPC triggers dialing.
- **CONNECTING**: TCP + TLS handshake in progress.
- **READY**: connection established, RPCs can proceed.
- **TRANSIENT_FAILURE**: connection lost; exponential backoff before retry.
- **SHUTDOWN**: `conn.Close()` called.

**`WaitForReady(true)` semantics**: if the channel is in TRANSIENT_FAILURE or CONNECTING when an RPC arrives, the RPC waits for the channel to reach READY (or the deadline expires). Without this flag, the RPC fails immediately with UNAVAILABLE.

---

## Debugging

**Inspect live HTTP/2 traffic with nghttp2:**
```bash
# Install: brew install nghttp2
nghttp -v -n --no-dep http://localhost:9090/grpc.health.v1.Health/Check
# Shows raw HTTP/2 frames including HPACK headers
```

**Measure flow control limits:**
```bash
# Enable gRPC debug logging
GRPC_GO_LOG_VERBOSITY_LEVEL=99 GRPC_GO_LOG_SEVERITY_LEVEL=info ./server 2>&1 | grep -i window
```

**Decode the 5-byte gRPC length prefix manually:**
```python
import struct
header = bytes.fromhex('000000001b')  # 5 bytes from a captured gRPC frame
compressed = header[0]
length = struct.unpack('>I', header[1:5])[0]
print(f"compressed={compressed}, body_length={length}")  # compressed=0, body_length=27
```

**Check ALPN negotiation:**
```bash
openssl s_client -connect api.example.com:9090 -alpn h2 | head -20
# Look for: ALPN protocol: h2
```

---

## Checkpoint

**Q1: Why must gRPC use `te: trailers`?**
A: HTTP/1.1 clients don't support trailers. The `te: trailers` header signals that this is an HTTP/2 client that understands trailers, enabling the server to send `grpc-status` and `grpc-message` in the trailer section. Without it, the server might fall back to a non-trailer response mode and gRPC status codes would have nowhere to go.

**Q2: What does the compression flag byte (byte 0 of the gRPC length prefix) indicate?**
A: `0` means the message body is not compressed. `1` means the body is compressed using the encoding negotiated in the `grpc-encoding` header (e.g., gzip). The receiver checks this flag before attempting to decompress.

**Q3: Why do you need `grpc.WithInitialWindowSize` in a high-throughput streaming service?**
A: The default 64 KiB flow control window fills up quickly for large streaming messages. When the window fills, `Send()` blocks waiting for the receiver to send `WINDOW_UPDATE` acknowledgements. For ML data pipelines or log streaming, increasing the window to 1–8 MiB reduces the number of round trips needed for acknowledgement and improves throughput.

**Q4: What is the difference between `grpc-status: 4` (DEADLINE_EXCEEDED) and `grpc-status: 1` (CANCELLED)?**
A: `DEADLINE_EXCEEDED` means the operation did not complete within the allocated time — the deadline passed. `CANCELLED` means the caller explicitly cancelled the operation (e.g., user closed a browser tab, or a service called `cancel()` on the context). Both surface as context errors in Go, but the codes give callers more precise information for logging and retry decisions.

**Q5: A gRPC server is behind an Nginx reverse proxy. After deployment, all gRPC calls fail with UNAVAILABLE or UNKNOWN. What is likely wrong?**
A: Nginx (or any HTTP/1.1 proxy) can't forward gRPC because gRPC requires HTTP/2 (the `te: trailers` header is HTTP/2-specific, and gRPC trailers can't be carried in HTTP/1.1). The proxy must be configured for HTTP/2 passthrough or HTTP/2 proxying. Alternatively, use grpc-gateway to convert gRPC to HTTP/1.1 REST at the edge.
