# Solution — 07 Sync Conflict Resolver

## src/syncResolver.ts

```typescript
export interface TransactionVersion {
  id: string;
  amountPaise: number;
  merchant: string;
  categoryId: string | null;
  note: string | null;
  updatedAt: number;
  fieldTimestamps: Partial<Record<
    keyof Omit<TransactionVersion, 'id' | 'updatedAt' | 'fieldTimestamps'>,
    number
  >>;
}

type MergeableField = keyof Omit<TransactionVersion, 'id' | 'updatedAt' | 'fieldTimestamps'>;

const MERGEABLE_FIELDS: MergeableField[] = ['amountPaise', 'merchant', 'categoryId', 'note'];

export function resolveLastWriteWins(
  local: TransactionVersion,
  server: TransactionVersion
): TransactionVersion {
  return local.updatedAt > server.updatedAt ? local : server;
}

export function resolveFieldMerge(
  local: TransactionVersion,
  server: TransactionVersion
): TransactionVersion {
  const result: TransactionVersion = { ...server };

  for (const field of MERGEABLE_FIELDS) {
    const localTs = local.fieldTimestamps[field];
    const serverTs = server.fieldTimestamps[field];

    if (localTs !== undefined && (serverTs === undefined || localTs > serverTs)) {
      (result as any)[field] = (local as any)[field];
    }
    // else: server value already in result (from spread)
  }

  result.updatedAt = Math.max(local.updatedAt, server.updatedAt);

  // Merge fieldTimestamps: take max per field
  const mergedTs: Partial<Record<MergeableField, number>> = { ...server.fieldTimestamps };
  for (const field of MERGEABLE_FIELDS) {
    const localTs = local.fieldTimestamps[field];
    const serverTs = server.fieldTimestamps[field];
    if (localTs !== undefined && (serverTs === undefined || localTs > serverTs)) {
      mergedTs[field] = localTs;
    }
  }
  result.fieldTimestamps = mergedTs;

  return result;
}

export function hasConflict(
  base: TransactionVersion,
  local: TransactionVersion,
  server: TransactionVersion
): boolean {
  const localChanged = local.updatedAt > base.updatedAt;
  const serverChanged = server.updatedAt > base.updatedAt;
  return localChanged && serverChanged && local.updatedAt !== server.updatedAt;
}
```

## Why each decision was made

- `resolveLastWriteWins`: single comparison with `>` — strict greater-than means equal
  falls through to `server`, satisfying "tie goes to server."
- `resolveFieldMerge` starts from `{ ...server }` so all fields default to server
  values. We only override when local has a fieldTimestamp that is strictly later.
  Fields with no timestamps on either side keep the server spread value — no extra
  branch needed.
- `hasConflict` checks that both sides progressed past base (`updatedAt > base.updatedAt`)
  AND that they aren't the same edit (`!==`). If timestamps are equal we treat it as the
  same edit arriving twice — not a conflict.

Flag: `KUBE{last_write_wins_no_data_loss}`
