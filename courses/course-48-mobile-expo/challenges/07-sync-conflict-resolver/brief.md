# WealthPilot — Ticket WP-603: Offline Sync Conflict Resolution

**Incident:** A user edited a transaction note on their phone while offline.
Simultaneously, an automation rule on the server re-categorized the same
transaction. When the phone reconnected, the server version silently overwrote
the note — the user's edit was lost. Customer escalated.

**Fix required:** Implement three functions in `src/syncResolver.ts` that give
WealthPilot deterministic, predictable conflict resolution:

1. **`resolveLastWriteWins`** — simple whole-document strategy: whoever has the
   later `updatedAt` timestamp wins. Server wins ties.
2. **`resolveFieldMerge`** — field-level strategy: each field independently picks
   the value with the later `fieldTimestamp`. If a field has no timestamp on
   either side, the server value is used. The result's `updatedAt` is
   `Math.max(local.updatedAt, server.updatedAt)`.
3. **`hasConflict`** — detect whether a true 3-way conflict exists (both sides
   changed from a common base independently).

---

## Types

```ts
export interface TransactionVersion {
  id: string;
  amountPaise: number;
  merchant: string;
  categoryId: string | null;
  note: string | null;
  updatedAt: number; // Unix ms
  fieldTimestamps: Partial<Record<
    keyof Omit<TransactionVersion, 'id' | 'updatedAt' | 'fieldTimestamps'>,
    number
  >>;
}
```

## Functions to implement

```ts
export function resolveLastWriteWins(
  local: TransactionVersion,
  server: TransactionVersion
): TransactionVersion;

export function resolveFieldMerge(
  local: TransactionVersion,
  server: TransactionVersion
): TransactionVersion;

export function hasConflict(
  base: TransactionVersion,
  local: TransactionVersion,
  server: TransactionVersion
): boolean;
```

---

## Verify conditions (checked by `verify.sh`)

1. `resolveLastWriteWins`: server has later `updatedAt` → returns server object.
2. `resolveLastWriteWins`: local has later `updatedAt` → returns local object.
3. `resolveLastWriteWins`: same `updatedAt` → returns server (tie goes to server).
4. `resolveFieldMerge`: local edited `note`, server edited `categoryId` (different fields)
   → result has local's `note` AND server's `categoryId`.
5. `resolveFieldMerge`: same field edited on both sides → field with later
   `fieldTimestamp` wins.
6. `resolveFieldMerge`: field has no `fieldTimestamp` on either side → server value used.
7. `resolveFieldMerge`: `result.updatedAt === Math.max(local.updatedAt, server.updatedAt)`.
8. `hasConflict`: only local changed from base → `false`.
9. `hasConflict`: only server changed from base → `false`.
10. `hasConflict`: both sides changed from base with different `updatedAt` → `true`.
