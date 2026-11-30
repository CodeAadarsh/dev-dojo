# Solution: Offline Mutation Queue

## The Complete Implementation

```typescript
// src/mutationQueue.ts
export interface QueuedMutation {
  id: string;
  type: string;
  payload: unknown;
  enqueuedAt: number;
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

export function createMutationQueue(storage: Map<string, QueuedMutation>): MutationQueueStore {
  return {
    async enqueue(mutation) {
      // Idempotency: skip if the id already exists
      if (storage.has(mutation.id)) return;
      storage.set(mutation.id, {
        ...mutation,
        enqueuedAt: Date.now(),
        attempts: 0,
      });
    },

    async flush(handler) {
      const items = Array.from(storage.values()).sort(
        (a, b) => a.enqueuedAt - b.enqueuedAt
      );
      let succeeded = 0;
      let failed = 0;
      for (const mutation of items) {
        try {
          await handler(mutation);
          storage.delete(mutation.id);
          succeeded++;
        } catch (err) {
          const updated: QueuedMutation = {
            ...mutation,
            attempts: mutation.attempts + 1,
            lastError: err instanceof Error ? err.message : String(err),
          };
          storage.set(mutation.id, updated);
          failed++;
        }
      }
      return { succeeded, failed };
    },

    async getAll() {
      return Array.from(storage.values()).sort(
        (a, b) => a.enqueuedAt - b.enqueuedAt
      );
    },

    async remove(id) {
      storage.delete(id);
    },

    async clear() {
      storage.clear();
    },
  };
}
```

## Why each piece matters

### Idempotency check in `enqueue`

```typescript
if (storage.has(mutation.id)) return;
```

This is the deduplication guard. The ID is a UUID generated at the call site (before the network request), not by the server. If the app sends a mutation, the response is lost (device killed mid-flight, connection dropped), and the app restarts, the same mutation will be retried with the same ID. Without this guard, you'd create a duplicate transaction in the user's WealthPilot history.

### Sorted flush

```typescript
.sort((a, b) => a.enqueuedAt - b.enqueuedAt)
```

FIFO ordering matters when mutations are causally related. If a user creates a transaction and then immediately edits its category while offline, the CREATE must be flushed before the UPDATE. Without ordering, the server receives the UPDATE for a transaction that doesn't exist yet and returns a 404 — the CREATE arrives later and creates it without the category.

### Error handling in flush

```typescript
const updated = { ...mutation, attempts: mutation.attempts + 1, lastError: err.message };
storage.set(mutation.id, updated);
failed++;
```

The flush does not stop on the first failure — it processes all items and reports the full `{ succeeded, failed }` breakdown. This is important: if 5 mutations are queued and item 2 fails (e.g., the server rejects a malformed payload), items 3–5 should still be attempted and may succeed.

The `attempts` count powers exponential backoff: after each failed flush of a mutation, you can compute `Math.min(1000 * 2 ** attempts, 60000)` as the next retry delay.

### Production wiring

In the real WealthPilot app, the `storage` Map is replaced with a Drizzle/SQLite table:

```typescript
// In production, use SQLite instead of Map
const queue = createMutationQueue(new DrizzleQueueAdapter(db));

// Flush when network comes back
NetInfo.addEventListener(state => {
  if (state.isInternetReachable) {
    queue.flush(async (m) => apiClient.send(m.type, m.payload));
  }
});
```

The interface is identical — the production adapter just persists to disk so the queue survives app restarts.

---

**Flag:** `KUBE{offline_first_local_db_is_truth}`
