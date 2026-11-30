# WealthPilot — Ticket WP-531: Optimistic Category Update

**Problem:** The transaction list flickers every time a user taps "categorize."
The app waits for the network round-trip before updating the UI — on a 4G
connection in India this can take 800 ms+. The PM wants the category tag to
appear immediately and silently rollback if the server rejects the request.

**Fix required:** Implement `createCategorizeMutation` in
`src/useCategorizeTx.ts` using TanStack Query v5's optimistic update pattern.

---

## Types

```ts
export interface Transaction {
  id: string;
  amountPaise: number;
  merchant: string;
  categoryId: string | null;
}

export interface CategorizeTxInput {
  transactionId: string;
  categoryId: string;
}

export type CategorizeApiCall = (input: CategorizeTxInput) => Promise<Transaction>;

export const TRANSACTIONS_QUERY_KEY = ['transactions'] as const;
```

## Function to implement

```ts
export function createCategorizeMutation(
  queryClient: QueryClient,
  apiCall: CategorizeApiCall
): UseMutationOptions<Transaction, Error, CategorizeTxInput>
```

## Required lifecycle hooks

| Hook | Behaviour |
|------|-----------|
| `onMutate(variables)` | Cancel in-flight queries → snapshot current cache → apply optimistic update → return `{ previousData }` |
| `onError(_err, _vars, context)` | Restore `context.previousData` to cache |
| `onSettled()` | Invalidate the transactions query so a fresh fetch is triggered |

### onMutate detail

```ts
await queryClient.cancelQueries({ queryKey: TRANSACTIONS_QUERY_KEY });
const previousData = queryClient.getQueryData<Transaction[]>(TRANSACTIONS_QUERY_KEY);
queryClient.setQueryData(TRANSACTIONS_QUERY_KEY, (old: Transaction[] | undefined) =>
  old?.map(tx =>
    tx.id === variables.transactionId
      ? { ...tx, categoryId: variables.categoryId }
      : tx
  ) ?? []
);
return { previousData };
```

---

## Verify conditions (checked by `verify.sh`)

1. After `onMutate`, the matching transaction in cache has the new `categoryId`.
2. After `onError` with the returned context, cache is fully restored to `previousData`.
3. After `onSettled`, the query is invalidated (marked stale / fetching).
4. The context from `onMutate` has a `previousData` field matching original cache.
5. When cache starts empty (`undefined`), `previousData` is `undefined` and the
   optimistic cache becomes `[]`.
6. TypeScript compiles with `npx tsc --noEmit`.
