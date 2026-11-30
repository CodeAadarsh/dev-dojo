# Protobuf Wire Format: Reading Binary

> Google's RPC infrastructure processes roughly 10^10 RPCs per second across all services — Ads, Search, YouTube, Maps. The underlying serialization is not JSON. It's protobuf, a binary format where every byte counts and field names never touch the wire. When a byte stream is corrupted, truncated, or misunderstood, the engineers who can read it raw are the ones who debug it in minutes rather than hours.

This module teaches the binary encoding from first principles. You will decode a byte sequence by hand, understand why the format is forward/backward compatible, and develop a cost intuition for why protobuf beats JSON by 3–10x in size and parsing speed.

---

## 1. Field Tags and Wire Types

Every serialized protobuf field begins with a **tag varint** that encodes two things:

```
tag = (field_number << 3) | wire_type
```

The lower 3 bits are the wire type. The remaining bits are the field number.

| Wire Type | ID | Used for |
|---|---|---|
| Varint | 0 | int32, int64, uint32, uint64, sint32, sint64, bool, enum |
| 64-bit | 1 | fixed64, sfixed64, double |
| Length-delimited | 2 | string, bytes, embedded messages, packed repeated fields |
| Start group | 3 | (deprecated; don't use) |
| End group | 4 | (deprecated; don't use) |
| 32-bit | 5 | fixed32, sfixed32, float |

For a `string name = 1` field:
- field_number = 1
- wire_type = 2 (length-delimited)
- tag = (1 << 3) | 2 = 10 = 0x0a

For an `int32 count = 2` field:
- field_number = 2
- wire_type = 0 (varint)
- tag = (2 << 3) | 0 = 16 = 0x10

---

## 2. Varint Encoding

Varints are variable-length integers. Each byte contributes **7 bits** of the value. The **most significant bit (MSB)** is a continuation bit: `1` means more bytes follow, `0` means this is the last byte. Groups are assembled **least-significant first** (little-endian order at the group level).

```
Encoding 300 (binary: 100101100):

  Split into 7-bit groups, LSB first:
    group 0 (least significant): 0101100 = 44
    group 1 (most significant):  0000010 = 2

  Set continuation bit on all groups except the last:
    byte 0: 1_0101100 = 0xAC  (continuation bit = 1, more follows)
    byte 1: 0_0000010 = 0x02  (continuation bit = 0, last byte)

  Wire: AC 02

  Decode:
    byte 0: 0xAC & 0x7F = 44 (0101100), MSB=1 → continue
    byte 1: 0x02 & 0x7F = 2  (0000010), MSB=0 → last
    value = 44 | (2 << 7) = 44 + 256 = 300 ✓
```

**Small integers are cheap**: the value 1 encodes to a single byte (0x01). The value 127 encodes to a single byte (0x7F). Values 128–16383 need two bytes. This is why protobuf int32 fields are compact for typical small values.

**Large negative numbers are expensive** with int32/int64: a negative int32 is a large positive 64-bit varint (10 bytes). Use `sint32`/`sint64` with ZigZag encoding for fields that often carry negative values.

---

## 3. ZigZag Encoding for Signed Integers

`sint32` and `sint64` use ZigZag encoding to map signed integers to unsigned before varint-encoding:

```
ZigZag(n) = (n << 1) ^ (n >> 31)   for sint32
ZigZag(n) = (n << 1) ^ (n >> 63)   for sint64

ZigZag(0)  = 0   → 1 byte
ZigZag(-1) = 1   → 1 byte
ZigZag(1)  = 2   → 1 byte
ZigZag(-2) = 3   → 1 byte
ZigZag(7)  = 14  → 1 byte
ZigZag(-7) = 13  → 1 byte
ZigZag(64) = 128 → 2 bytes

Decode: n = (zigzag >>> 1) ^ -(zigzag & 1)
  ZigZag value 13:
    13 >>> 1 = 6
    13 & 1 = 1 → -(1) = 0xFFFFFFFF (-1 in two's complement)
    6 ^ 0xFFFFFFFF = 0xFFFFFFF9 = -7 ✓
```

**When to use `sint32` vs `int32`**: if a field stores temperature offsets, error codes, or other values that are often small and negative, use `sint32`. Latitude/longitude in microdegrees can be large but signed — use `sint32` or `sint64` for those too.

---

## 4. Length-Delimited Fields

Wire type 2 (length-delimited) encodes:
1. The tag varint
2. The length varint (byte count of the payload)
3. The payload bytes

```
Encoding: string name = 1, value = "Alice"

  Tag: (1 << 3) | 2 = 0x0a
  Length: 5 (len("Alice")) = 0x05
  Payload: 'A'=0x41 'l'=0x6c 'i'=0x69 'c'=0x63 'e'=0x65

  Wire: 0a 05 41 6c 69 63 65

Encoding: bytes data = 2, value = {0x01, 0x02, 0x03}

  Tag: (2 << 3) | 2 = 0x12
  Length: 3 = 0x03
  Payload: 01 02 03

  Wire: 12 03 01 02 03
```

**Embedded messages** use the same encoding: the message is serialized recursively and treated as a bytes field.

```proto
message Address { string city = 1; }
message Person  { string name = 1; Address address = 2; }
```

Encoding `Person{name: "Bob", address: {city: "SF"}}`:
```
Field 1 (name="Bob"): 0a 03 42 6f 62
Field 2 (address):
  Tag: (2 << 3) | 2 = 0x12
  Address encoded: {city="SF"} → 0a 02 53 46  (field 1, len 2, "SF")
  Length of address bytes: 4
  Wire for field 2: 12 04 0a 02 53 46

Full: 0a 03 42 6f 62 12 04 0a 02 53 46
```

---

## 5. Decode a Byte Stream by Hand

```
Message schema:
  message WireChallenge {
    string answer  = 1;  // wire type 2
    int32  version = 2;  // wire type 0 (varint)
    sint32 offset  = 3;  // wire type 0 (ZigZag varint)
  }

Byte sequence (hex):
  0a 25 4b 55 42 45 7b 76 61 72 69 6e 74 5f 69 73
  5f 6c 69 74 74 6c 65 5f 65 6e 64 69 61 6e 5f 62
  61 73 65 31 32 38 7d 10 2a 18 0d

Step 1: byte 0 = 0x0a = 00001010
  wire_type = 0x0a & 0x07 = 2 (length-delimited)
  field_num  = 0x0a >> 3  = 1

Step 2: byte 1 = 0x25 = 37  → length = 37 bytes

Step 3: bytes 2–38 = 37 ASCII bytes → "KUBE{varint_is_little_endian_base128}"

Step 4: byte 39 = 0x10 = 00010000
  wire_type = 0x10 & 0x07 = 0 (varint)
  field_num  = 0x10 >> 3  = 2

Step 5: byte 40 = 0x2a = 42  → MSB=0, value = 42

Step 6: byte 41 = 0x18 = 00011000
  wire_type = 0x18 & 0x07 = 0 (varint)
  field_num  = 0x18 >> 3  = 3

Step 7: byte 42 = 0x0d = 13  → MSB=0, ZigZag value = 13
  Decoded: (13 >> 1) ^ -(13 & 1) = 6 ^ -1 = -7

Result: answer="KUBE{varint_is_little_endian_base128}", version=42, offset=-7
```

---

## 6. Forward and Backward Compatibility

Protobuf achieves wire compatibility through two rules:

1. **Unknown fields are preserved, not rejected.** When a new server reads a message from an old client, fields added in the new schema (unknown to the old client) are simply absent. When a new client reads from an old server, fields unknown to the old server are ignored and default values are used.

2. **Field numbers are identity, not names.** Renaming `name` to `username` changes nothing on the wire — field 1 is still field 1. This is why renaming is safe.

```proto
// v1 — compiled into old client
message User { string name = 1; }

// v2 — compiled into new server
message User {
  string username = 1; // renamed: safe — field 1 is still field 1 on the wire
  string email    = 2; // added: safe — old clients don't send it; new server sees ""
}
```

**The dangerous case**: reusing a retired field number for a different type.

```proto
// v1
message Config { string endpoint = 3; }

// v2 — WRONG
message Config {
  // endpoint removed but NOT reserved
  int32 timeout_ms = 3;  // reuses field 3 — old "endpoint" bytes interpreted as int32
}
```

Old clients still serialize `endpoint` (string, wire type 2) at field 3. New servers expect field 3 to be wire type 0 (varint) for `timeout_ms`. When field 3 arrives as wire type 2, the server encounters a parse error.

---

## 7. `proto3` Defaults vs `optional`

In proto3, all scalar fields have default values when absent from the wire:

| Type | Default |
|---|---|
| string | `""` |
| int32, int64, uint32, uint64, float, double | `0` |
| bool | `false` |
| enum | first value (which must be 0) |
| message | nil pointer |

**A field set to its default value is NOT written to the wire.** `age = 0` in a proto3 message produces no bytes for field `age`. This saves space but means you can't distinguish "not set" from "explicitly set to zero" — both look like the absence of field bytes.

```go
// Proto3: no way to distinguish nil from 0
message Counter { int32 value = 1; }

c := &Counter{Value: 0}
// Serialized: empty bytes! Field 1 is absent.
// A receiver decodes this as Value=0.
// Same as if the sender never set Value.
```

**`optional` restores field presence** (available since proto3 optional syntax):

```proto
message Counter {
  optional int32 value = 1; // nullable: has_value(), value()
}
```

Generated Go code gets `GetValue() int32` and the field is a pointer `*int32`. A nil pointer means "not set"; a pointer to 0 means "explicitly set to zero."

---

## 8. Packed Repeated Fields

For repeated scalar fields, proto3 uses packed encoding by default: all values are written consecutively in a single length-delimited field (wire type 2) rather than repeating the tag for each value.

```proto
message Scores { repeated int32 values = 1; }

Scores{values: [1, 300, 7]}

Packed encoding:
  Tag: (1 << 3) | 2 = 0x0a   (wire type 2 — length-delimited)
  Payload: varint(1) varint(300) varint(7) = 01 AC 02 07
  Length: 4 bytes
  Wire: 0a 04 01 AC 02 07

Unpacked (old proto2 style, one tag per value):
  Wire: 08 01 08 AC 02 08 07  (3 × (tag + value))
```

Packed encoding is more compact for numeric arrays. The receiver must check if a repeated field arrived packed (wire type 2) or unpacked (wire type 0) — both are valid for backward compatibility.

---

## 9. The Cost Model vs JSON

```
JSON: {"name":"Alice","age":30,"tags":["go","grpc"]}
Size: 47 bytes

Protobuf (string name=1, int32 age=2, repeated string tags=3):
  Field 1 "Alice": 0a 05 41 6c 69 63 65 = 7 bytes
  Field 2 30:      10 1e               = 2 bytes
  Field 3 "go":    1a 02 67 6f         = 4 bytes
  Field 3 "grpc":  1a 04 67 72 70 63   = 6 bytes
  Total:                               = 19 bytes

Compression ratio: 47 / 19 ≈ 2.5×
```

For deeply nested or large numeric arrays, the ratio is 5–10×. Protobuf also avoids:
- Key string parsing (JSON must parse `"name"` as a string key every time)
- Number string conversion (`30` in JSON is the two-byte string "30"; protobuf encodes it as 0x1e)
- Delimiter handling (commas, braces, quotes)

Protobuf is typically **3–10× smaller** and **2–5× faster to serialize/deserialize** than JSON on modern hardware. At 10^10 RPCs/second, those multipliers matter.

---

## ASCII Diagram: Wire Format Layout

```
Protobuf message on the wire:

┌─────────────────────────────────────────────────────────────┐
│  Field 1 (string, wire type 2):                             │
│  ┌────────┬──────────┬──────────────────────────────────┐  │
│  │ tag    │  length  │  payload (UTF-8 bytes)            │  │
│  │ 1 byte │  1+ byte │  <length> bytes                   │  │
│  │ 0x0a   │  0x05    │  41 6c 69 63 65 ("Alice")         │  │
│  └────────┴──────────┴──────────────────────────────────┘  │
│                                                             │
│  Field 2 (int32 varint, wire type 0):                       │
│  ┌────────┬──────────────────────────────────────────────┐  │
│  │ tag    │  varint value                                │  │
│  │ 1 byte │  1+ bytes (MSB continuation, 7 bits/byte)   │  │
│  │ 0x10   │  0x2a (= 42)                                │  │
│  └────────┴──────────────────────────────────────────────┘  │
│                                                             │
│  Field 3 (sint32 ZigZag, wire type 0):                      │
│  ┌────────┬──────────────────────────────────────────────┐  │
│  │ tag    │  ZigZag-encoded varint                       │  │
│  │ 0x18   │  0x0d (ZigZag(−7) = 13)                     │  │
│  └────────┴──────────────────────────────────────────────┘  │
└─────────────────────────────────────────────────────────────┘
  Fields appear in any order. Unknown fields are skipped.
  Absent fields use the type's default value.
```

---

## Debugging

**Raw decode without a .proto file:**
```bash
# protoc can decode raw bytes even without the schema
printf '\x0a\x05\x41\x6c\x69\x63\x65\x10\x2a' | protoc --decode_raw
# Output:
# 1: "Alice"
# 2: 42
```

**Decode with a schema:**
```bash
printf '\x0a\x05\x41\x6c\x69\x63\x65\x10\x2a' | \
  protoc --decode=mypackage.User --proto_path=. user.proto
```

**Wireshark dissection of live gRPC (h2c):**
```bash
tcpdump -i lo -w /tmp/grpc.pcap port 9090
# Open in Wireshark → Analyze → Decode As → HTTP2
# Then right-click a DATA frame → Decode as → Protobuf (if schema is loaded)
```

**grpcurl verbose mode shows the 5-byte length prefix:**
```bash
grpcurl -plaintext -v -d '{"name":"Alice"}' localhost:9090 pkg.Service/Method
# Shows HTTP/2 frames with gRPC message framing visible
```

---

## Checkpoint

**Q1: Why is `sint32` more efficient than `int32` for a field that stores -1?**
A: `int32 value = -1` is encoded as a 10-byte varint (two's complement 64-bit negative number). `sint32 value = -1` ZigZag-encodes to 1, which is a 1-byte varint. For fields with frequent small negative values, `sint32` is 10× smaller.

**Q2: What does `0x12` as a field tag tell you?**
A: `0x12 = 0b00010010`. Lower 3 bits: `010 = 2` (wire type: length-delimited). Upper bits: `0x12 >> 3 = 2` (field number 2). So this is field 2 and the next byte(s) encode the payload length.

**Q3: You remove field 5 from a proto. No `reserved 5` is added. A year later, a new field `int32 timeout = 5` is added. What breaks?**
A: Old clients (compiled with the original schema that had field 5 as a different type, e.g., `string url = 5`) still serialize field 5 as wire type 2 (length-delimited). New servers expect field 5 to be wire type 0 (varint). The receiver encounters wire type 2 where it expects 0, producing a parse error. The correct fix: `reserved 5; reserved "url";` before adding `timeout`.

**Q4: A proto3 `bool active = 1` field is set to `false`. How many bytes does it contribute to the serialized message?**
A: Zero. `false` is the default value for bool in proto3. Default values are not written to the wire. The absence of field 1 on the wire is indistinguishable from `active = false`.

**Q5: What is the total wire size of `int32 count = 1; value = 1000`?**
A: Tag byte (0x08) + varint(1000). 1000 in binary is 1111101000. Split into 7-bit groups: 1101000 (104) and 0000111 (7). With continuation: byte 0 = 0xE8 (1 + 1101000), byte 1 = 0x07. Total: 1 (tag) + 2 (varint) = 3 bytes.
