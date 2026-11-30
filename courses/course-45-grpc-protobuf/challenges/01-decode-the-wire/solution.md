# Solution: Decode the Wire

## Step-by-step decode of `challenge.bin`

The 43-byte message encodes three fields. Work from left to right.

### Setup

```bash
bash courses/course-45-grpc-protobuf/challenges/01-decode-the-wire/setup.sh
xxd ~/.kube-dojo-work/course-45/01-decode-the-wire/challenge.bin
```

The hex dump:
```
00000000: 0a25 4b55 4245 7b76 6172 696e 745f 6973  .%KUBE{varint_is
00000010: 5f6c 6974 746c 655f 656e 6469 616e 5f62  _little_endian_b
00000020: 6173 6531 3238 7d10 2a18 0d              ase128}.*..
```

### Field 1: answer (string)

| Byte | Hex | Meaning |
|------|-----|---------|
| 0 | `0x0a` | Tag: `0x0a >> 3 = 1` (field 1), `0x0a & 0x07 = 2` (wire type 2: length-delimited) |
| 1 | `0x25` | Length: `0x25 = 37` bytes follow |
| 2–38 | 37 bytes | UTF-8 string: `KUBE{varint_is_little_endian_base128}` |

Bytes 2–38 in ASCII:
```
4b 55 42 45 7b  → K U B E {
76 61 72 69 6e 74 5f  → v a r i n t _
69 73 5f  → i s _
6c 69 74 74 6c 65 5f  → l i t t l e _
65 6e 64 69 61 6e 5f  → e n d i a n _
62 61 73 65 31 32 38 7d  → b a s e 1 2 8 }
```

**Field 1 value: `KUBE{varint_is_little_endian_base128}`**

### Field 2: version (int32 varint)

| Byte | Hex | Meaning |
|------|-----|---------|
| 39 | `0x10` | Tag: `0x10 >> 3 = 2` (field 2), `0x10 & 0x07 = 0` (wire type 0: varint) |
| 40 | `0x2a` | Varint: MSB=0 (single byte), value = `0x2a = 42` |

**Field 2 value: `42`**

### Field 3: offset (sint32, ZigZag)

| Byte | Hex | Meaning |
|------|-----|---------|
| 41 | `0x18` | Tag: `0x18 >> 3 = 3` (field 3), `0x18 & 0x07 = 0` (wire type 0: varint) |
| 42 | `0x0d` | Varint: MSB=0 (single byte), ZigZag value = `0x0d = 13` |

ZigZag decode: `(13 >> 1) ^ -(13 & 1) = 6 ^ -1 = -7`

**Field 3 value: `-7`**

## The Flag

```
KUBE{varint_is_little_endian_base128}
```

## Why varint is little-endian base-128

Protobuf encodes integers by splitting them into 7-bit groups and storing the groups **least-significant-first** (little-endian order at the group level). Each group is 7 bits plus a 1-bit continuation flag in the MSB. The name "base-128" comes from each group encoding values 0–127 (7 bits = 2^7 = 128 possible values). Putting the least significant group first means you can read the value from a stream without knowing the total byte count upfront — you stop when you see a byte with MSB=0.

## Why field numbers matter more than field names

The decoded bytes contain no field names — only field numbers and wire types. If a sender encoded `string answer = 1` and a receiver decodes `string query = 1`, they communicate successfully because field 1 is field 1 regardless of what either side calls it. Renaming a field breaks nothing at the wire level. Renumbering a field breaks everything.
