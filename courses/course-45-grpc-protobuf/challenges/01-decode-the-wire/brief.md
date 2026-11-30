# Decode the Wire: Protobuf by Hand

A code review comment in a shared telemetry library:

> *"We're sending 2 TB/day of event data. I changed the serialization from JSON to protobuf last week.
> Nobody noticed the wire format or verified the encoding. If a field tag gets corrupted, do we even
> know how to debug it without a schema? Let's document exactly how to read a raw protobuf byte sequence."*

Your answer: yes. You can decode any protobuf message by hand. This challenge makes you do it.

---

## Background: The Protobuf Wire Format

Protobuf encodes each field as a **(field_tag, value)** pair. The field tag combines the field number and wire type in a single varint:

```
tag = (field_number << 3) | wire_type
```

**Wire types:**

| Type | ID | Meaning | Used for |
|------|----|---------|----------|
| Varint | 0 | Variable-length integer | int32, int64, uint32, bool, enum, sint32, sint64 |
| 64-bit | 1 | Fixed 8 bytes, little-endian | fixed64, sfixed64, double |
| Length-delimited | 2 | 4-byte length prefix + bytes | string, bytes, embedded messages, repeated packed |
| 32-bit | 5 | Fixed 4 bytes, little-endian | fixed32, sfixed32, float |

**Varint encoding** (base-128, little-endian groups):
- Each byte contributes 7 bits of the value.
- The MSB (bit 7) is a **continuation bit**: 1 = more bytes follow, 0 = last byte.
- Groups are assembled **least-significant first**.

Example: encode `300`
```
300 in binary: 1_0010_1100

Split into 7-bit groups (LSB first): 0101100 (44), 0000010 (2)

Add continuation bits:
  byte 0: 1_0101100 = 0xAC  (bit 7 set: more follows)
  byte 1: 0_0000010 = 0x02  (bit 7 clear: last byte)

Wire: AC 02
Decode: (0xAC & 0x7F) | ((0x02 & 0x7F) << 7) = 44 | (2 << 7) = 44 + 256 = 300 ✓
```

**ZigZag encoding** for `sint32` / `sint64` (signed integers that are often small):
```
ZigZag(n) = (n << 1) ^ (n >> 31)   # for sint32

ZigZag(0)  = 0
ZigZag(-1) = 1
ZigZag(1)  = 2
ZigZag(-2) = 3
ZigZag(7)  = 14
ZigZag(-7) = 13   ← used in this challenge

Decode: n = (zigzag >>> 1) ^ -(zigzag & 1)
         13 >>> 1 = 6
         13 & 1   = 1 → -(1) = all 1s (0xFFFFFFFF)
         6 ^ 0xFFFFFFFF = -7 ✓
```

**Length-delimited fields** (wire type 2):
```
[tag varint][length varint][length bytes of data]
```
For strings, the data is UTF-8 encoded text.

---

## Mission

`setup.sh` plants a 43-byte binary file `challenge.bin` in your work directory along with a hex dump and the message schema.

The file encodes a `WireChallenge` message:

```proto
message WireChallenge {
  string answer = 1;   // wire type 2: length-delimited string
  int32  version = 2;  // wire type 0: varint
  sint32 offset  = 3;  // wire type 0: ZigZag-encoded varint
}
```

Your task: **decode the byte sequence by hand and read the value of field 1 (`answer`).**

That string value is the flag. Submit it in the platform.

---

## Walkthrough (the method, not the answer)

Run setup.sh, then inspect the hex dump:

```bash
bash courses/course-45-grpc-protobuf/challenges/01-decode-the-wire/setup.sh
cat ~/.kube-dojo-work/course-45/01-decode-the-wire/hexdump.txt
```

Work through the bytes from left to right:

1. **Read the first byte.** It's the field tag.
   - `tag & 0x07` = wire type
   - `tag >> 3` = field number
2. **For wire type 2 (length-delimited):** the next byte is the length L. Read L bytes as ASCII text.
3. **For wire type 0 (varint):** collect bytes while the MSB is 1; the last byte has MSB 0. Assemble the value LSB-first.
4. Repeat for the next field.

You should encounter three fields: a long string (field 1), a small integer (field 2), and a ZigZag integer (field 3).

The flag is the ASCII text of field 1.

---

## Verify

No `verify.sh` for this challenge — it's a discovery flag. Decode the bytes, read the string, submit it.

If you want a sanity check, the planted `check.py` script runs the same decode in Python. Run it only after you've done the hand decode:

```bash
cd ~/.kube-dojo-work/course-45/01-decode-the-wire && python3 check.py
```

---

## Why This Matters

When a protobuf-encoded message is corrupted in transit (truncated, bit-flip, partial write), the only way to diagnose it is reading raw bytes. Tools like `protoc --decode_raw`, Wireshark's protobuf dissector, and `xxd` all do what you just did manually. Understanding the wire format is also the prerequisite for understanding:
- How protobuf achieves forward/backward compatibility (unknown fields are skipped, not rejected)
- Why renaming a field is safe but renumbering it is fatal (names are stripped; numbers are on the wire)
- How gRPC message framing works (a 5-byte length prefix before each protobuf message)

Field numbers are identity. Wire types are contract. Everything else is metadata.
