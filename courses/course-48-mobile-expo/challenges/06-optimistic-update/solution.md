# Solution — 06 Optimistic Update with Rollback

## src/useCategorizeTx.ts

```typescript
import { QueryClient, UseMutationOptions } from '@tanstack/react-query';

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

export function createCategorizeMutation(
  queryClient: QueryClient,
  apiCall: CategorizeApiCall
): UseMutationOptions<Transaction, Error, CategorizeTxInput> {
  return {
    mutationFn: apiCall,

    async onMutate(variables) {
      await queryClient.cancelQueries({ queryKey: TRANSACTIONS_QUERY_KEY });
      const previousData = queryClient.getQueryData<Transaction[]>(TRANSACTIONS_QUERY_KEY);
      queryClient.setQueryData(
        TRANSACTIONS_QUERY_KEY,
        (old: Transaction[] | undefined) =>
          old?.map(tx =>
            tx.id === variables.transactionId
              ? { ...tx, categoryId: variables.categoryId }
              : tx
          ) ?? []
      );
      return { previousData };
    },

    onError(_err, _vars, context) {
      queryClient.setQueryData(TRANSACTIONS_QUERY_KEY, (context as any)?.previousData);
    },

    onSettled() {
      queryClient.invalidateQueries({ queryKey: TRANSACTIONS_QUERY_KEY });
    },
  };
}
```

## Why each decision was made

- `cancelQueries` prevents a stale background fetch from overwriting the optimistic
  update immediately after `setQueryData`.
- Snapshotting `previousData` before `setQueryData` ensures we always have a clean
  rollback target, even if `onMutate` is called multiple times in quick succession.
- Returning `{ previousData }` from `onMutate` is TanStack Query v5's convention —
  the object is passed as `context` to `onError` and `onSettled`.
- `onError` uses `context?.previousData` (optional chaining) because context is
  `undefined` when `onMutate` was never registered.
- `onSettled` runs after both success and error, so the cache always gets a fresh
  server fetch regardless of outcome.

Flag: `KUBE{optimistic_ui_rollback_on_failure}`
