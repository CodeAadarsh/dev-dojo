# Offline-First Architecture

Mobile apps live in a world where connectivity is a privilege, not a guarantee. 2G in rural India, the Mumbai Metro tunnel, airplane mode — your app must work before the network ever appears. This module builds the mental model and the concrete machinery for offline-first WealthPilot.

## The Network Is a Lie

In web development the server is authoritative. Next.js ISR, SWR, React Server Components — all assume the server is reachable. The worst failure mode is a stale cache; the page eventually loads.

Mobile flips this. The failure mode is *normal operation*. A user opens WealthPilot in a train tunnel: no signal. They log a ₹2,500 expense. If your app requires connectivity to record that transaction, you have failed the user.

The mental model shift:

| Web (Next.js) | Mobile (Expo) |
|---|---|
| Server is source of truth | Local DB is source of truth |
| Cache invalidated on revalidate | Server sync'd in background |
| Network failure = error state | Network failure = silent queue |
| Optimistic UI is optional | Optimistic UI is the default |

**India-specific reality.** TRAI reports median 4G speeds of 15–20 Mbps in Tier-1 cities but 2–5 Mbps in Tier-2/3. BSNL users in rural areas still see EDGE (< 1 Mbps with 300–1000 ms latency). An app that fires `fetch()` and waits will hang for 10+ seconds before timing out.

The rule: **every user action must complete immediately against local state**. Network is the eventual consistency mechanism, not the gating condition.

## Local DB as Source of Truth

WealthPilot's data model:

- **Transactions** — user enters manually or imports from bank statement
- **Accounts** — HDFC, SBI, ICICI balances
- **Budget** — monthly category limits in paise

All of this lives in SQLite via `expo-sqlite` v14. The write path is:

1. Write to SQLite — synchronous, never fails
2. Return to UI immediately
3. Enqueue the mutation for background sync
4. When network is available, replay the queue

The read path is always from SQLite, never from a network response directly. The sync brings server state *into* SQLite; components read from SQLite. This is the inverse of Next.js SWR where `useSWR` populates local state from a network response.

```typescript
// db/schema.ts — Drizzle schema for offline-first WealthPilot
import { sqliteTable, text, integer, index } from 'drizzle-orm/sqlite-core';

export const transactions = sqliteTable('transactions', {
  id: text('id').primaryKey(),
  accountId: text('account_id').notNull(),
  amountPaise: integer('amount_paise').notNull(),
  description: text('description').notNull(),
  categoryId: text('category_id'),
  transactedAt: integer('transacted_at', { mode: 'timestamp' }).notNull(),
  syncedAt: integer('synced_at', { mode: 'timestamp' }),
  deletedAt: integer('deleted_at', { mode: 'timestamp' }),
  serverVersion: integer('server_version').default(0),
}, (t) => [
  index('transactions_account_id_idx').on(t.accountId),
  index('transactions_synced_at_idx').on(t.syncedAt),
]);

export const pendingMutations = sqliteTable('pending_mutations', {
  id: text('id').primaryKey(),
  idempotencyKey: text('idempotency_key').notNull().unique(),
  entity: text('entity').notNull(),
  operation: text('operation', { enum: ['create', 'update', 'delete'] }).notNull(),
  payload: text('payload').notNull(),
  createdAt: integer('created_at', { mode: 'timestamp' }).notNull().$defaultFn(() => new Date()),
  attempts: integer('attempts').default(0).notNull(),
  lastAttemptAt: integer('last_attempt_at', { mode: 'timestamp' }),
  failReason: text('fail_reason'),
}, (t) => [
  index('pending_mutations_entity_idx').on(t.entity),
]);

export type PendingMutation = typeof pendingMutations.$inferSelect;
export type NewPendingMutation = typeof pendingMutations.$inferInsert;
```

## NetInfo — Knowing When You're Truly Online

`isConnected` and `isInternetReachable` are not the same thing.

- `isConnected: true` means the device has a network interface (WiFi, cellular). The hotel captive portal counts.
- `isInternetReachable: true` means the device successfully pinged an external endpoint. This is what you want.

You can be `isConnected: true` and `isInternetReachable: false` on:
- Hotel/airport captive portals
- Corporate WiFi with outbound filtering
- SIM inserted but no data plan

```typescript
// hooks/useNetworkStatus.ts
import NetInfo, { NetInfoState, useNetInfo } from '@react-native-community/netinfo';
import { useEffect, useRef, useCallback } from 'react';

export type NetworkStatus = {
  isOnline: boolean;
  connectionType: string | null;
  isWifi: boolean;
  isCellular: boolean;
};

export function useNetworkStatus(): NetworkStatus {
  const netInfo = useNetInfo();

  return {
    isOnline: netInfo.isInternetReachable === true,
    connectionType: netInfo.type,
    isWifi: netInfo.type === 'wifi',
    isCellular: netInfo.type === 'cellular',
  };
}

type OnlineChangeHandler = (isOnline: boolean) => void;

export function useOnlineTransition(onComeOnline: OnlineChangeHandler): void {
  const wasOnlineRef = useRef<boolean | null>(null);

  useEffect(() => {
    const unsubscribe = NetInfo.addEventListener((state: NetInfoState) => {
      const isNowOnline = state.isInternetReachable === true;

      if (wasOnlineRef.current === false && isNowOnline) {
        onComeOnline(true);
      }

      wasOnlineRef.current = isNowOnline;
    });

    NetInfo.fetch().then((state) => {
      wasOnlineRef.current = state.isInternetReachable === true;
    });

    return unsubscribe;
  }, [onComeOnline]);
}
```

The `useOnlineTransition` hook fires only on the **transition** from offline to online — that's the trigger to flush the mutation queue. Avoid firing on every NetInfo event; you'd flush on every cellular handoff.

## The Mutation Queue

Every write that hasn't been confirmed by the server lives in the pending mutations table. Each mutation carries an **idempotency key** (UUID v4) so the server can deduplicate retries.

The replay algorithm:
1. `flush()` is called when the app comes online
2. Pull all pending mutations ordered by `createdAt` ASC
3. For each, POST to the server with `Idempotency-Key` header
4. On 2xx: delete from queue
5. On 4xx (bad payload): delete from queue, log the error
6. On 5xx or network error: increment `attempts`, set `lastAttemptAt`, back off exponentially

```typescript
// services/MutationQueue.ts
import { eq, asc, lt } from 'drizzle-orm';
import * as Crypto from 'expo-crypto';
import { db } from '@/db/client';
import { pendingMutations, type NewPendingMutation, type PendingMutation } from '@/db/schema';

type MutationOperation = 'create' | 'update' | 'delete';

type QueueEntry = {
  entity: string;
  operation: MutationOperation;
  payload: Record<string, unknown>;
};

type FlushHandler = (
  entry: PendingMutation & { parsedPayload: Record<string, unknown> }
) => Promise<void>;

const MAX_ATTEMPTS = 5;
const BASE_BACKOFF_MS = 1000;

function backoffMs(attempts: number): number {
  return Math.min(BASE_BACKOFF_MS * 2 ** attempts, 30_000);
}

function isRetryable(attempts: number, lastAttemptAt: Date | null): boolean {
  if (attempts >= MAX_ATTEMPTS) return false;
  if (!lastAttemptAt) return true;
  const elapsed = Date.now() - lastAttemptAt.getTime();
  return elapsed >= backoffMs(attempts);
}

export class MutationQueue {
  async enqueue(entry: QueueEntry): Promise<string> {
    const idempotencyKey = await Crypto.randomUUIDAsync();

    const existing = await db
      .select()
      .from(pendingMutations)
      .where(eq(pendingMutations.idempotencyKey, idempotencyKey))
      .limit(1);

    if (existing.length > 0) {
      return existing[0].id;
    }

    const id = await Crypto.randomUUIDAsync();
    const newMutation: NewPendingMutation = {
      id,
      idempotencyKey,
      entity: entry.entity,
      operation: entry.operation,
      payload: JSON.stringify(entry.payload),
      createdAt: new Date(),
      attempts: 0,
    };

    await db.insert(pendingMutations).values(newMutation);
    return id;
  }

  async flush(handler: FlushHandler): Promise<{ flushed: number; failed: number }> {
    const pending = await db
      .select()
      .from(pendingMutations)
      .orderBy(asc(pendingMutations.createdAt));

    let flushed = 0;
    let failed = 0;

    for (const mutation of pending) {
      if (!isRetryable(mutation.attempts, mutation.lastAttemptAt)) {
        continue;
      }

      try {
        await handler({
          ...mutation,
          parsedPayload: JSON.parse(mutation.payload) as Record<string, unknown>,
        });

        await db.delete(pendingMutations).where(eq(pendingMutations.id, mutation.id));
        flushed++;
      } catch (err) {
        const isClientError =
          err instanceof Error && err.message.startsWith('4');

        if (isClientError) {
          await db.delete(pendingMutations).where(eq(pendingMutations.id, mutation.id));
          failed++;
        } else {
          await db
            .update(pendingMutations)
            .set({
              attempts: mutation.attempts + 1,
              lastAttemptAt: new Date(),
              failReason: err instanceof Error ? err.message : String(err),
            })
            .where(eq(pendingMutations.id, mutation.id));
        }
      }
    }

    return { flushed, failed };
  }

  async clear(): Promise<void> {
    await db.delete(pendingMutations);
  }

  async pendingCount(): Promise<number> {
    const rows = await db.select().from(pendingMutations);
    return rows.length;
  }
}

export const mutationQueue = new MutationQueue();
```

## The useSyncManager Hook

The sync manager coordinates three triggers:
1. Network comes back online (NetInfo transition)
2. App comes to foreground (AppState)
3. Manual trigger (pull-to-refresh)

```typescript
// hooks/useSyncManager.ts
import { useEffect, useCallback, useRef } from 'react';
import { AppState, AppStateStatus } from 'react-native';
import NetInfo from '@react-native-community/netinfo';
import { mutationQueue } from '@/services/MutationQueue';
import { syncTransactions, syncAccounts } from '@/services/syncHandlers';
import type { PendingMutation } from '@/db/schema';

type SyncState = {
  isSyncing: boolean;
  lastSyncAt: Date | null;
  pendingCount: number;
};

type SyncHandlerEntry = PendingMutation & {
  parsedPayload: Record<string, unknown>;
};

async function defaultFlushHandler(entry: SyncHandlerEntry): Promise<void> {
  switch (entry.entity) {
    case 'transaction':
      await syncTransactions(entry);
      break;
    case 'account':
      await syncAccounts(entry);
      break;
    default:
      throw new Error(`Unknown mutation entity: ${entry.entity}`);
  }
}

export function useSyncManager(): {
  triggerSync: () => Promise<void>;
  isSyncing: boolean;
  pendingCount: number;
} {
  const isSyncingRef = useRef(false);
  const pendingCountRef = useRef(0);

  const triggerSync = useCallback(async () => {
    if (isSyncingRef.current) return;

    const netState = await NetInfo.fetch();
    if (netState.isInternetReachable !== true) return;

    isSyncingRef.current = true;

    try {
      const { flushed } = await mutationQueue.flush(defaultFlushHandler);
      pendingCountRef.current = await mutationQueue.pendingCount();

      if (flushed > 0) {
        console.log(`[SyncManager] Flushed ${flushed} mutations`);
      }
    } finally {
      isSyncingRef.current = false;
    }
  }, []);

  useEffect(() => {
    let wasOnline: boolean | null = null;

    const unsubscribeNet = NetInfo.addEventListener((state) => {
      const isNowOnline = state.isInternetReachable === true;
      if (wasOnline === false && isNowOnline) {
        triggerSync();
      }
      wasOnline = isNowOnline;
    });

    const appStateSub = AppState.addEventListener(
      'change',
      (nextState: AppStateStatus) => {
        if (nextState === 'active') {
          triggerSync();
        }
      }
    );

    NetInfo.fetch().then((state) => {
      wasOnline = state.isInternetReachable === true;
      if (wasOnline) {
        triggerSync();
      }
    });

    mutationQueue.pendingCount().then((count) => {
      pendingCountRef.current = count;
    });

    return () => {
      unsubscribeNet();
      appStateSub.remove();
    };
  }, [triggerSync]);

  return {
    triggerSync,
    isSyncing: isSyncingRef.current,
    pendingCount: pendingCountRef.current,
  };
}
```

## Sync Strategies

**Last-Write-Wins (LWW)** — suitable for most WealthPilot fields. The server accepts the client's value if `clientUpdatedAt > serverUpdatedAt`. Simple. Works well for fields that only one device edits (transaction amount, category assignment).

**Field-level timestamps** — when multiple devices edit different fields of the same record, LWW at the row level causes data loss. Field-level timestamps track `updatedAt` per field. For WealthPilot: a user might edit a transaction's description on iPhone and its category on the web app simultaneously. Field-level LWW preserves both.

**CRDTs** — Conflict-free Replicated Data Types. Needed for truly collaborative apps (think Figma, Notion). The math guarantees eventual consistency regardless of operation order. Yjs and Automerge are the popular libraries. For a single-user personal finance app like WealthPilot, CRDTs are massive overkill.

WealthPilot strategy: **LWW for amounts/dates, field-level timestamps for descriptions and categories**. No CRDTs.

## TanStack Query Offline Mode

TanStack Query v5 has first-class offline support via `networkMode` and `PersistQueryClient`.

```typescript
// providers/QueryProvider.tsx
import React from 'react';
import { QueryClient } from '@tanstack/react-query';
import { PersistQueryClientProvider } from '@tanstack/react-query-persist-client';
import { createAsyncStoragePersister } from '@tanstack/query-async-storage-persister';
import AsyncStorage from '@react-native-async-storage/async-storage';

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      networkMode: 'offlineFirst',
      staleTime: 1000 * 60 * 5,
      gcTime: 1000 * 60 * 60 * 24,
      retry: (failureCount, error) => {
        if (error instanceof Error && error.message.startsWith('4')) return false;
        return failureCount < 3;
      },
    },
    mutations: {
      networkMode: 'offlineFirst',
    },
  },
});

const asyncStoragePersister = createAsyncStoragePersister({
  storage: AsyncStorage,
  key: 'WEALTHPILOT_QUERY_CACHE',
  throttleTime: 1000,
});

export function QueryProvider({ children }: { children: React.ReactNode }) {
  return (
    <PersistQueryClientProvider
      client={queryClient}
      persistOptions={{
        persister: asyncStoragePersister,
        maxAge: 1000 * 60 * 60 * 24 * 7,
        buster: '1',
      }}
    >
      {children}
    </PersistQueryClientProvider>
  );
}
```

`networkMode: 'offlineFirst'` means queries run immediately without waiting for network. `PersistQueryClient` serializes the entire query cache to AsyncStorage and rehydrates on app launch — users see their last-known data before the first network request completes.

For mutations that must succeed eventually, pair the queue with `useMutation`:

```typescript
// hooks/useAddTransaction.ts
import { useMutation, useQueryClient } from '@tanstack/react-query';
import { db } from '@/db/client';
import { transactions } from '@/db/schema';
import { mutationQueue } from '@/services/MutationQueue';
import * as Crypto from 'expo-crypto';

type NewTransaction = {
  accountId: string;
  amountPaise: number;
  description: string;
  categoryId: string | null;
  transactedAt: Date;
};

export function useAddTransaction() {
  const queryClient = useQueryClient();

  return useMutation({
    mutationFn: async (input: NewTransaction) => {
      const id = await Crypto.randomUUIDAsync();

      await db.insert(transactions).values({
        id,
        accountId: input.accountId,
        amountPaise: input.amountPaise,
        description: input.description,
        categoryId: input.categoryId ?? null,
        transactedAt: input.transactedAt,
      });

      await mutationQueue.enqueue({
        entity: 'transaction',
        operation: 'create',
        payload: { id, ...input, transactedAt: input.transactedAt.toISOString() },
      });

      return id;
    },
    onSuccess: () => {
      queryClient.invalidateQueries({ queryKey: ['transactions'] });
      queryClient.invalidateQueries({ queryKey: ['account-balance'] });
    },
  });
}
```

The SQLite write happens inside `mutationFn` and always succeeds. The UI gets the optimistic update. The server sync happens in the background via `useSyncManager`.

## Debugging

**Checking NetInfo state at runtime.** In Expo Go or development build, `console.log(await NetInfo.fetch())` in a button press handler. The `isInternetReachable` field is `null` until NetInfo performs its first check — this is not "offline", it's "unknown". Wait for it to resolve before making decisions.

**Simulating offline in iOS Simulator.** Network Link Conditioner in Xcode (Additional Tools for Xcode → Hardware IO Tools). Set "100% Loss" to simulate no connectivity. For Android emulator: Extended Controls → Cellular → Voice Status: None.

**Inspecting the SQLite pending_mutations table.** Expo's `expo-sqlite` v14 supports a debug mode. Install `expo-drizzle-studio-plugin` to get a Drizzle Studio browser UI via the Expo dev menu. Run `npx expo install expo-drizzle-studio-plugin` and register in `app/_layout.tsx`.

**TanStack Query Devtools.** Use `@tanstack/react-query-devtools` via the React Native Debugger or as a floating overlay. Inspect which queries are `stale`, `fetching`, `paused` (paused = waiting for network).

**Mutation queue not flushing.** Most common cause: `isInternetReachable` returns `null` permanently in the simulator because the simulator doesn't implement ICMP pings the same way. Test on a real device or mock `NetInfo.fetch()` in development.

**AppState 'active' fires on every notification tap.** Your `triggerSync` on `active` will fire more often than expected. The `isSyncingRef` guard prevents concurrent flushes, but log the triggers to understand the cadence.

## Checkpoint

1. What is the difference between `isConnected: true` and `isInternetReachable: true` in NetInfo? Give a real-world scenario where they differ.

2. Explain why WealthPilot writes to SQLite first rather than sending the mutation to the server and updating local state on success.

3. What is an idempotency key and why must every queued mutation carry one? What happens if you retry a "create transaction" mutation without an idempotency key?

4. The `MutationQueue.flush()` method deletes a mutation on HTTP 4xx but retries on 5xx. Why is this the correct behavior? What class of 4xx errors might you want to handle differently?

5. What does `networkMode: 'offlineFirst'` change in TanStack Query v5 behavior compared to the default `'online'` mode?

6. `PersistQueryClient` stores the query cache in AsyncStorage. What data should you NOT store there, and why? (Hint: consider what WealthPilot query data looks like.)

7. The exponential backoff in `MutationQueue` caps at 30 seconds. Why cap it? What problem does uncapped exponential backoff cause in a mobile context?

8. A user adds a ₹5,000 UPI transaction while offline. They then delete it while still offline. When they come online, what should the sync manager do? How would you represent this in the pending_mutations table?
