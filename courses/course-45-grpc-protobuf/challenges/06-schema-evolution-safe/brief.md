# Schema Evolution: Safe vs Breaking

A PR description:

> *"Cleaned up the product catalog proto. Renamed price_cents to price_usd and bumped to int64
> for international markets. Removed the unused sku field and the DRAFT status (we never use it).
> Added description and weight for the new shipping integration. Also added CreateProduct RPC.
> Should be backward compatible — proto3 is designed for evolution, right?"*

It is not. Three of the six changes in this PR will cause data corruption or unmarshal errors
in production. Your job is to identify them.

This is not a trick question about edge cases. It's about the fundamental rule of protobuf
evolution: **field numbers are the wire identity of a field**. The name, the Go struct field,
and the documentation are all ephemeral. The number is permanent.

---

## Context

```
~/.kube-dojo-work/course-45/06-schema-evolution-safe/
├── catalog_v1.proto          ← the original schema (what clients compiled against)
├── catalog_v2_proposed.proto ← the proposed PR (changes A through F labelled)
├── rubric.md                 ← each change explained
└── answers.txt               ← fill in your 3 breaking change letters
```

```bash
bash courses/course-45-grpc-protobuf/challenges/06-schema-evolution-safe/setup.sh
```

---

## Background: The Protobuf Compatibility Rules

**What is "backward compatible"?**
An old client (compiled against v1) must be able to call a new server (compiled against v2)
and receive a valid, meaningful response. No panics, no corrupt data.

**What is "forward compatible"?**
A new client (compiled against v2) must be able to call an old server (compiled against v1)
without breaking. The old server may not know about new fields, but it must not crash.

**Safe changes:**
- Add a new field with a NEW field number (old clients ignore it; new clients see the default)
- Add a new RPC to a service (old servers return UNIMPLEMENTED; not a data corruption issue)
- Rename a field (names are not on the wire; only field numbers are)
- Add a new enum value (old clients see it as 0/UNSPECIFIED; that's acceptable)

**Breaking changes:**
- Change the type of an existing field number (old and new disagree on how to decode field N)
- Reuse a retired field number for a new field of a different type (immediate wire mismatch)
- Remove an enum value WITHOUT `reserved N` (old data with that value becomes corrupted)

**Dangerous but not immediately breaking:**
- Remove a field WITHOUT `reserved N` — old clients still send that field number and the new server ignores it as unknown, so no corruption *today*. But without `reserved N`, a future developer can assign an incompatible type to that number, turning a future change into an immediate wire mismatch.

---

## The Six Candidate Changes

Open `catalog_v2_proposed.proto` and read the comments. The changes are:

| Label | Change | Your task: safe or breaking? |
|-------|--------|------------------------------|
| A | Added new RPC `CreateProduct` | ? |
| B | `price_cents (int32, field 3)` → `price_usd (int64, field 3)` | ? |
| C | `sku` (field 8) removed without `reserved` | ? |
| D | New field `description` at field number 9 | ? |
| E | New field `weight_grams (int32)` at field number **8** | ? |
| F | `PRODUCT_STATUS_DRAFT` enum value removed without `reserved` | ? |

---

## Mission

1. Read both proto files carefully.
2. For each of the 6 changes, decide: safe or breaking?
3. Edit `answers.txt` and write exactly 3 letters (the breaking ones).
4. Run verify.sh.

```bash
# Edit answers.txt
# Then verify:
bash courses/course-45-grpc-protobuf/challenges/06-schema-evolution-safe/verify.sh
```

---

## Why This Matters at Scale

At Google, the gRPC style guide states: "Avoid changing the type of a field. If you must change the type, the change must be wire-compatible." At Stripe, every API field has a deprecation timeline measured in years, not weeks, because millions of integrations may be using it.

The `buf breaking` command enforces these rules automatically in CI. But understanding WHY a change is breaking — not just that the tool flagged it — is what distinguishes an API designer from someone who follows a linter.

One production story: an engineering team at a large fintech company "cleaned up" their transaction proto by renaming `amount_cents (int32, field 3)` to `amount_usd (float, field 3)`. Old clients continued sending int32 wire format for field 3. New servers decoded those bytes as a 32-bit IEEE float. The result was that transaction amounts were silently interpreted as random floating-point garbage. The bug was live for 6 hours before discovery. The fix required a rollback of every service in the mesh.

Field numbers are forever.
