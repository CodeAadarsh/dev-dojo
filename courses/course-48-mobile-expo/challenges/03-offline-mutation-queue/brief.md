# Offline Mutation Queue

A bug report lands from the field team: *"WealthPilot transactions entered on the Mumbai metro (no signal for 15 minutes) are silently dropped. The user added 4 transactions offline. When the train reached the next station and signal returned, nothing synced. The local DB has the data but the server never got the mutations."*

The root cause: there is no mutation queue. The app fires API calls directly, and when they fail (timeout/no-network), the error is swallowed and the operation is lost.

Your task: implement a correct offline mutation queue that persists operations, flushes them in FIFO order when online, deduplicates by idempotency key, and handles partial flush failures gracefully.

## Context

`setup.sh` creates a TypeScript project in:

```
~/.kube-dojo-work/course-48/03-offline-mutation-queue/
├── package.json
├── tsconfig.json
└── src/
    └── mutationQueue.ts    ← implement this
```

## Prerequisites

```bash
cd ~/.kube-dojo-work/course-48/03-offline-mutation-queue
npm install
```

## The Interface

You must implement and export:

```typescript
export interface QueuedMutation {
  id: string;        // idempotency key (UUID)
  type: string;      // e.g. 'CREATE_TRANSACTION', 'UPDATE_TRANSACTION'
  payload: unknown;
  enqueuedAt: number; // Date.now()
  attempts: number;
  lastError?: string;
}

export interface FlushResult {
  succeeded: number;
  failed: number;
}

export interface MutationQueueStore {
  enqueue(mutation: Omit<QueuedMutation, 'enqueuedAt' | 'attempts'>): Promise<void>;
  flush(handler: (m: QueuedMutation) => Promise<void>): Promise<FlushResult>;
  getAll(): Promise<QueuedMutation[]>;
  remove(id: string): Promise<void>;
  clear(): Promise<void>;
}

export function createMutationQueue(storage: Map<string, QueuedMutation>): MutationQueueStore;
```

The `storage` parameter is a `Map<string, QueuedMutation>` — this makes it testable without SQLite. In production you would swap in a Drizzle/SQLite-backed store.

## Mission

Implement `createMutationQueue` so all hidden tests pass.

### Rules

1. **`enqueue`** — if the same `id` already exists, do nothing (idempotency). Otherwise insert with `enqueuedAt: Date.now()` and `attempts: 0`.

2. **`flush`** — iterate items sorted by `enqueuedAt` ascending. For each:
   - Call `handler(mutation)`.
   - On success: remove the item from storage.
   - On failure (handler throws): increment `attempts`, store `lastError` (the error message), keep in storage.
   - Return `{ succeeded, failed }` counts.

3. **`getAll`** — return all items sorted by `enqueuedAt` ascending.

4. **`remove`** — delete a single item by `id`.

5. **`clear`** — delete all items.

### What verify.sh checks

```
1. enqueue adds item to storage
2. flush calls handler in enqueuedAt order (FIFO)
3. flush removes item on handler success
4. flush keeps item on handler failure, increments attempts, sets lastError
5. enqueue same id twice → only 1 item in storage (idempotency)
6. flush on empty queue → { succeeded: 0, failed: 0 }
7. flush with 1 success + 1 failure → { succeeded: 1, failed: 1 }, failed item remains
8. getAll returns sorted ascending by enqueuedAt
```

## Why This Matters

Mobile apps in India operate on BSNL 2G, Jio edge-network, offline in metro tunnels, and airplane mode. A WealthPilot user spending money on a trip that records 10 transactions offline needs every single one to sync when they reconnect. The idempotency key (UUID assigned at creation, before the API call) ensures that if a network request is sent but the response is lost mid-flight (the app gets killed, or the response is dropped), retrying with the same key is safe — the server deduplicates by key.

## Run the sample test

```bash
cd ~/.kube-dojo-work/course-48/03-offline-mutation-queue
npx jest --testPathPattern sample
```

## Verify

```bash
bash courses/course-48-mobile-expo/challenges/03-offline-mutation-queue/verify.sh
```

All checks green → flag printed.
