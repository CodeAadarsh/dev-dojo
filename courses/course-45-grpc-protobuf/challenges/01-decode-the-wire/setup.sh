#!/usr/bin/env bash
# Plants the "Decode the Wire" challenge: a raw protobuf byte sequence
# and a schema file. Idempotent — re-running overwrites files in the work dir.
set -euo pipefail

SLUG="01-decode-the-wire"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

# Binary file: a protobuf-encoded message.
# Schema (see schema.proto):
#   message WireChallenge {
#     string answer = 1;   // wire type 2 (length-delimited)
#     int32  version = 2;  // wire type 0 (varint)
#     sint32 offset  = 3;  // wire type 0 (varint, ZigZag encoded)
#   }
# Encoded values:
#   answer  = "KUBE{varint_is_little_endian_base128}"  (37 bytes)
#   version = 42
#   offset  = -7  (ZigZag(−7) = 13)
#
# Full hex: 0a 25 <37 flag bytes> 10 2a 18 0d  (43 bytes total)
printf '\x0a\x25\x4b\x55\x42\x45\x7b\x76\x61\x72\x69\x6e\x74\x5f\x69\x73\x5f\x6c\x69\x74\x74\x6c\x65\x5f\x65\x6e\x64\x69\x61\x6e\x5f\x62\x61\x73\x65\x31\x32\x38\x7d\x10\x2a\x18\x0d' > "$WORK/challenge.bin"

# Human-readable hex dump so the learner can inspect it
xxd "$WORK/challenge.bin" > "$WORK/hexdump.txt" 2>/dev/null || \
  od -A x -t x1z "$WORK/challenge.bin" > "$WORK/hexdump.txt"

# Proto schema so the learner knows the message structure
cat > "$WORK/schema.proto" << 'EOF'
syntax = "proto3";
package wire.v1;
option go_package = "dojo/wiredemo;wiredemo";

// WireChallenge is the message encoded in challenge.bin.
// Decode it by hand: field tags, wire types, varint values.
message WireChallenge {
  // Field 1: wire type 2 (length-delimited) — a UTF-8 string
  string answer = 1;

  // Field 2: wire type 0 (varint) — an int32
  int32 version = 2;

  // Field 3: wire type 0 (varint, ZigZag-encoded) — a sint32
  sint32 offset = 3;
}
EOF

# A Python helper to verify a decode attempt (optional tooling)
cat > "$WORK/check.py" << 'PYEOF'
#!/usr/bin/env python3
"""Quick sanity-check: decodes challenge.bin using the Python protobuf library.
Run only if you have `pip install protobuf` — not required for the challenge."""
import sys
import struct

with open("challenge.bin", "rb") as f:
    data = bytearray(f.read())

pos = 0
while pos < len(data):
    b = data[pos]; pos += 1
    field_num = b >> 3
    wire_type = b & 0x07
    if wire_type == 0:
        val = 0; shift = 0
        while True:
            b2 = data[pos]; pos += 1
            val |= (b2 & 0x7f) << shift
            shift += 7
            if not (b2 & 0x80):
                break
        print(f"field {field_num} (varint): {val}")
    elif wire_type == 2:
        length = data[pos]; pos += 1
        raw = data[pos:pos+length]; pos += length
        print(f"field {field_num} (length-delimited, {length} bytes): {raw.decode()!r}")
PYEOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Files planted:"
echo "  challenge.bin  — raw protobuf bytes (43 bytes)"
echo "  hexdump.txt    — hex dump of the binary"
echo "  schema.proto   — message definition (field numbers + types)"
echo ""
echo "Mission: decode challenge.bin by hand and extract the value of field 1."
echo ""
echo "Inspect the hex dump:"
echo "  cat $WORK/hexdump.txt"
echo ""
echo "Optional sanity check (requires python3):"
echo "  cd $WORK && python3 check.py"
