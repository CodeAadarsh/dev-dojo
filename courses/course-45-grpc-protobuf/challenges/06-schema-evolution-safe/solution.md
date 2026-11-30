# Solution: Schema Evolution — Safe vs Breaking

## The Breaking Changes: B, E, F

### Change B — BREAKING: Type change on field 3 (int32 → int64)

```
OLD: int32 price_cents = 3;
NEW: int64 price_usd   = 3;
```

Both `int32` and `int64` use wire type 0 (varint). For small values (< 2^31), the encoding is
identical and old clients can decode new data without issue. However:

1. For values > 2^31 (possible with int64 price_usd if the value represents large amounts),
   old clients truncate the high 32 bits → **data corruption** (wrong amount).
2. The semantic meaning changed: `price_cents` in cents vs `price_usd` presumably in dollars
   or cents but different currency. Even if the encoding is compatible, the interpretation
   is different — old code computing `price_cents / 100.0` for the dollar value will give
   wrong results.

The rename alone is safe. The type change is breaking for large values.

### Change E — BREAKING: Field number 8 reused with a different type

```
OLD: string sku = 8;         (wire type 2: length-delimited)
NEW: int32 weight_grams = 8; (wire type 0: varint)
```

Old clients serializing `sku = "ABC-123"` produce field 8 with wire type 2 (length-delimited).
New servers expecting field 8 as wire type 0 (varint) will encounter a 7-byte string prefixed
by a length byte — none of which is a valid varint — and **fail to unmarshal** with an error.

This is the most dangerous change and the reason `reserved 8` exists. The fix is:
```proto
reserved 8;
reserved "sku";
int32 weight_grams = 9;  // new field number
```

### Change F — BREAKING: Enum value removed without reserved

```
OLD: PRODUCT_STATUS_DRAFT = 3;
NEW: (removed, no reserved)
```

Old clients with products where `status = PRODUCT_STATUS_DRAFT` serialize field 7 as varint 3.
New servers decoding field 7 (varint 3) look up enum value 3, find nothing, and fall back to
the default value 0 (`PRODUCT_STATUS_UNSPECIFIED`). Products that were DRAFT now appear as
UNSPECIFIED — **data silently changes meaning**.

The fix:
```proto
enum ProductStatus {
  PRODUCT_STATUS_UNSPECIFIED = 0;
  PRODUCT_STATUS_ACTIVE = 1;
  PRODUCT_STATUS_DISCONTINUED = 2;
  reserved 3;
  reserved "PRODUCT_STATUS_DRAFT";
}
```

---

## The Safe Changes: A, C, D

### Change A — SAFE: New RPC added

Adding a new RPC to a service is safe. Old clients don't know about it and won't call it.
If a new client calls `CreateProduct` on an old server, the server returns `UNIMPLEMENTED`.
No data corruption.

### Change C — SAFE NOW but DANGEROUS FUTURE: Field removed without reserved

```
OLD: string sku = 8;
NEW: (removed, no reserved)
```

Removing a field without `reserved` is **not immediately breaking** — old clients still send
field 8, and the new server treats it as an unknown field and ignores it. No corruption today.

BUT without `reserved 8`, a future developer can assign a new, incompatible field to number 8
(which is exactly what Change E does). The correct practice is always `reserved 8; reserved "sku"`.

This is a "not breaking today, but lays a trap" change. `buf breaking` flags it as a violation.

### Change D — SAFE: New field at new field number 9

```
NEW: string description = 9;
```

Old clients don't know about field 9. They ignore it when reading new server responses.
New clients reading old server responses see the zero value for field 9 (`""`).
This is exactly how protobuf forward/backward compatibility works for additive changes.

---

## The answers.txt

```
B
E
F
```

## Running buf breaking

To catch these automatically in CI:
```bash
buf breaking --against '.git#branch=main'
```

Output would flag:
- Change B: `Field "3" on message "Product": changed type from "int32" to "int64"`
- Change E: `Field "8" on message "Product": changed type from "string" to "int32"`
- Change F: `Enum value "3" on enum "ProductStatus": removed`
- Change C: `Field "8" on message "Product": removed without reserving field number`
