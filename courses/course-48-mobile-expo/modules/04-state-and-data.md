# State and Data

> **Module 04 · Course 48** — On the web, your data fetching lives in `getServerSideProps` or React Server Components. On mobile there is no server rendering — every screen is a client, and the client owns its data lifecycle. This module covers TanStack Query v5 on mobile, Drizzle + expo-sqlite for offline-first storage, and the WealthPilot money model that keeps paise arithmetic exact.

---

## TanStack Query on Mobile

The TanStack Query v5 API is identical on mobile and web — `QueryClient`, `useQuery`, `useMutation`, cache keys, invalidation. The difference is lifecycle: on web, `useQuery` refetches when the browser window regains focus. On mobile, windows don't exist. The equivalent is `AppState` transitioning to `'active'` when the user brings the app to the foreground.

You already added the `AppState` listener in `_layout.tsx` (Module 01). When the app becomes active, `queryClient.invalidateQueries()` marks all cached queries as stale, and any mounted component with a stale query triggers a background refetch.

The `QueryClient` configuration that makes sense for mobile:

```typescript
const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 1000 * 60 * 5,          // 5 minutes: don't refetch if data is fresh
      gcTime: 1000 * 60 * 60 * 24,       // 24 hours: keep in memory even when no subscribers
      retry: 2,                            // retry failed requests twice
      refetchOnWindowFocus: false,         // no-op on mobile, disable explicitly for clarity
      networkMode: 'offlineFirst',         // serve cached data even when offline
    },
    mutations: {
      retry: 0,                            // mutations should not silently retry
      networkMode: 'always',
    },
  },
});
```

`networkMode: 'offlineFirst'` is the mobile-specific setting. With this, `useQuery` will return cached data immediately without waiting for the network, then refetch in the background when connectivity is available. This is the behavior users expect from mobile apps.

---

## QueryClient Persistence

On mobile, the process is killed by the OS when the app is backgrounded for too long. The QueryClient's in-memory cache is lost. `@tanstack/react-query-persist-client` serializes the entire cache to AsyncStorage on every write (throttled) and restores it on startup.

The persister integrates with `PersistQueryClientProvider`:

```typescript
import { PersistQueryClientProvider } from '@tanstack/react-query-persist-client';
import { createAsyncStoragePersister } from '@tanstack/query-async-storage-persister';
import AsyncStorage from '@react-native-async-storage/async-storage';

const persister = createAsyncStoragePersister({
  storage: AsyncStorage,
  key: 'WEALTHPILOT_QUERY_CACHE',
  throttleTime: 2000,
  serialize: JSON.stringify,
  deserialize: JSON.parse,
});

// In _layout.tsx — wraps the entire app
<PersistQueryClientProvider
  client={queryClient}
  persistOptions={{
    persister,
    maxAge: 1000 * 60 * 60 * 24 * 7,  // 7 days max cache age
    buster: '1',                         // increment to bust the entire cache on schema changes
  }}
>
  {children}
</PersistQueryClientProvider>
```

When you change the data shape of a query (a new field on `Transaction`, a renamed key), bump `buster` to invalidate all persisted caches on next startup. Otherwise users who already have the app installed will hydrate stale cache with the wrong shape.

---

## The WealthPilot Money Model

This is the most important rule in this codebase. It is not negotiable.

**All monetary values are stored and transported as integer paise. Never as rupees. Never as floats.**

The reason is floating-point arithmetic:

```
0.1 + 0.2 === 0.30000000000000004
```

When your user pays ₹52.50, the SQLite row stores `5250`. When you display it, you divide and format. When you do arithmetic (sum a month's transactions), you sum integers.

```typescript
// WRONG — never do this
const amount = 52.50;                   // float, loses precision over sums
const stored = amount * 100;            // 5249.999999999999 on some inputs

// RIGHT
const amountPaise = 5250;              // integer, exact
const display = formatPaise(5250);     // ₹52.50
```

The arithmetic rules:
- **Store:** `INTEGER NOT NULL` in SQLite. TypeScript type: `number` (not `bigint` — SQLite integers fit in JS safe integers for typical amounts up to ₹90 crore).
- **Add/subtract:** `a + b` on integers. No rounding needed.
- **Multiply by rate (GST, fee %):** `Math.round(amountPaise * rate)`. Always round after the last multiplication, never intermediate values.
- **Divide (split bills):** `Math.floor(totalPaise / n)` and `remainder = totalPaise % n` (give remainder to first person or last person, document the choice).
- **Input from user:** User types `"52.50"`. Parse: `Math.round(parseFloat("52.50") * 100)` = `5250`. Always use `Math.round` when converting user input.
- **Display:** `formatPaise(paise)` using `Intl.NumberFormat('en-IN')` for Indian digit grouping (1,00,000 not 100,000).

```typescript
export function formatPaise(paise: number): string {
  if (!Number.isInteger(paise)) {
    throw new Error(`formatPaise received non-integer: ${paise}`);
  }
  const isNegative = paise < 0;
  const abs = Math.abs(paise);
  const rupees = Math.floor(abs / 100);
  const paiseRemainder = abs % 100;
  const formatted = new Intl.NumberFormat('en-IN', {
    maximumFractionDigits: 0,
    minimumFractionDigits: 0,
  }).format(rupees);
  return `${isNegative ? '-' : ''}₹${formatted}.${paiseRemainder.toString().padStart(2, '0')}`;
}

export function parsePaise(input: string): number {
  const cleaned = input.replace(/[₹,\s]/g, '');
  const parsed = parseFloat(cleaned);
  if (isNaN(parsed)) throw new Error(`Invalid amount: "${input}"`);
  return Math.round(parsed * 100);
}
```

---

## Drizzle + expo-sqlite

`expo-sqlite` ships a SQLite driver that works with the new architecture. Drizzle ORM provides TypeScript-first schema definition and query building. The combo gives you a type-safe, offline-first database with zero external dependencies.

Setup:

```typescript
// db/client.ts
import { drizzle } from 'drizzle-orm/expo-sqlite';
import { openDatabaseSync } from 'expo-sqlite';

const expoDb = openDatabaseSync('wealthpilot.db', { enableChangeListener: true });
export const db = drizzle(expoDb);
```

The `enableChangeListener: true` option activates Drizzle's `useLiveQuery` reactive hook — when a write happens to a table, all `useLiveQuery` hooks subscribed to that table automatically re-run their query. This is the mobile equivalent of React Query's `invalidateQueries`, but for local SQLite writes.

Migrations with Drizzle Kit:

```bash
npx drizzle-kit generate   # generate a migration file from schema changes
npx drizzle-kit push       # apply migrations to the SQLite file
```

For Expo, run migrations at app startup using `migrate` from `drizzle-orm/expo-sqlite/migrator`:

```typescript
import { migrate } from 'drizzle-orm/expo-sqlite/migrator';
import migrations from '../drizzle/migrations';

export async function runMigrations() {
  await migrate(db, migrations);
}
```

Call `runMigrations()` in `_layout.tsx` before rendering the app, inside a `useEffect` or `useMigrations` hook.

---

## Zustand for Auth + Prefs

Zustand is a minimal state manager that works identically on web and mobile. For WealthPilot, it owns two slices: auth state (token, user) and user preferences (currency display, theme).

The `persist` middleware serializes state to storage. For auth tokens on mobile, use `expo-secure-store` (encrypted keychain/keystore) instead of AsyncStorage (plaintext):

```typescript
import { create } from 'zustand';
import { persist, createJSONStorage } from 'zustand/middleware';
import * as SecureStore from 'expo-secure-store';

const secureStorage = {
  getItem: async (name: string) => SecureStore.getItemAsync(name),
  setItem: async (name: string, value: string) =>
    SecureStore.setItemAsync(name, value),
  removeItem: async (name: string) => SecureStore.deleteItemAsync(name),
};

type AuthState = {
  token: string | null;
  userId: string | null;
  isAuthenticated: boolean;
  isLoading: boolean;
  setAuth: (token: string, userId: string) => void;
  clearAuth: () => void;
  setLoading: (loading: boolean) => void;
};

export const useAuthStore = create<AuthState>()(
  persist(
    (set) => ({
      token: null,
      userId: null,
      isAuthenticated: false,
      isLoading: true,
      setAuth: (token, userId) =>
        set({ token, userId, isAuthenticated: true, isLoading: false }),
      clearAuth: () =>
        set({ token: null, userId: null, isAuthenticated: false, isLoading: false }),
      setLoading: (loading) => set({ isLoading: loading }),
    }),
    {
      name: 'wealthpilot-auth',
      storage: createJSONStorage(() => secureStorage),
      onRehydrateStorage: () => (state) => {
        state?.setLoading(false);
      },
    },
  ),
);
```

The `onRehydrateStorage` callback fires after the persisted state is restored from SecureStore. It sets `isLoading: false`, which unblocks the auth guard in `(app)/_layout.tsx`. Without this, the app shows a spinner until `isLoading` is manually set to false.

---

## Code Snippet 1 — Drizzle Schema and `formatPaise`

```typescript
// db/schema.ts
import { sqliteTable, integer, text, real } from 'drizzle-orm/sqlite-core';
import { sql } from 'drizzle-orm';

export const categories = sqliteTable('categories', {
  id: text('id').primaryKey(),
  name: text('name').notNull(),
  color: text('color').notNull(),
  icon: text('icon').notNull(),
});

export const transactions = sqliteTable('transactions', {
  id: text('id').primaryKey(),
  userId: text('user_id').notNull(),
  amountPaise: integer('amount_paise').notNull(),
  merchant: text('merchant').notNull(),
  note: text('note'),
  categoryId: text('category_id').references(() => categories.id),
  type: text('type', { enum: ['debit', 'credit'] }).notNull(),
  createdAt: integer('created_at', { mode: 'timestamp' })
    .notNull()
    .default(sql`(unixepoch())`),
  syncedAt: integer('synced_at', { mode: 'timestamp' }),
  isDeleted: integer('is_deleted', { mode: 'boolean' })
    .notNull()
    .default(false),
  upiRef: text('upi_ref'),
  upiVpa: text('upi_vpa'),
});

export type Transaction = typeof transactions.$inferSelect;
export type NewTransaction = typeof transactions.$inferInsert;

// db/money.ts
export function formatPaise(paise: number): string {
  if (!Number.isInteger(paise)) {
    throw new Error(`formatPaise received non-integer value: ${paise}`);
  }
  const isNegative = paise < 0;
  const abs = Math.abs(paise);
  const rupees = Math.floor(abs / 100);
  const paiseRemainder = abs % 100;
  const formatted = new Intl.NumberFormat('en-IN', {
    maximumFractionDigits: 0,
    minimumFractionDigits: 0,
  }).format(rupees);
  return `${isNegative ? '-' : ''}₹${formatted}.${paiseRemainder.toString().padStart(2, '0')}`;
}

export function parsePaise(input: string): number {
  const cleaned = input.replace(/[₹,\s]/g, '').trim();
  if (cleaned === '' || cleaned === '-') {
    throw new Error('Empty amount');
  }
  const parsed = parseFloat(cleaned);
  if (isNaN(parsed) || !isFinite(parsed)) {
    throw new Error(`Invalid amount string: "${input}"`);
  }
  return Math.round(parsed * 100);
}

export function addPaise(a: number, b: number): number {
  return a + b;
}

export function applyRatePaise(amountPaise: number, ratePercent: number): number {
  return Math.round(amountPaise * (ratePercent / 100));
}
```

---

## Code Snippet 2 — `useTransactions` with optimistic updates

```typescript
// hooks/use-transactions.ts
import { useQuery, useMutation, useQueryClient } from '@tanstack/react-query';
import { eq, desc, and } from 'drizzle-orm';
import { db } from '../db/client';
import { transactions, NewTransaction, Transaction } from '../db/schema';
import { useAuthStore } from '../store/auth-store';
import { generateId } from '../lib/id';

const QUERY_KEY = (userId: string) => ['transactions', userId] as const;

export function useTransactions() {
  const { userId } = useAuthStore();
  const queryClient = useQueryClient();

  const query = useQuery({
    queryKey: QUERY_KEY(userId ?? ''),
    queryFn: async (): Promise<Transaction[]> => {
      if (!userId) return [];
      return db
        .select()
        .from(transactions)
        .where(
          and(
            eq(transactions.userId, userId),
            eq(transactions.isDeleted, false),
          ),
        )
        .orderBy(desc(transactions.createdAt));
    },
    enabled: !!userId,
    staleTime: 1000 * 30,
  });

  const addMutation = useMutation({
    mutationFn: async (input: {
      amountPaise: number;
      merchant: string;
      categoryId: string;
      type: 'debit' | 'credit';
      note?: string;
      upiRef?: string;
      upiVpa?: string;
    }): Promise<Transaction> => {
      if (!userId) throw new Error('Not authenticated');
      if (!Number.isInteger(input.amountPaise)) {
        throw new Error('amountPaise must be an integer');
      }
      if (input.amountPaise <= 0) {
        throw new Error('amountPaise must be positive');
      }

      const newTransaction: NewTransaction = {
        id: generateId(),
        userId,
        amountPaise: input.amountPaise,
        merchant: input.merchant.trim(),
        categoryId: input.categoryId,
        type: input.type,
        note: input.note?.trim() ?? null,
        createdAt: new Date(),
        syncedAt: null,
        isDeleted: false,
        upiRef: input.upiRef ?? null,
        upiVpa: input.upiVpa ?? null,
      };

      await db.insert(transactions).values(newTransaction);
      return newTransaction as Transaction;
    },

    onMutate: async (input) => {
      if (!userId) return;
      await queryClient.cancelQueries({ queryKey: QUERY_KEY(userId) });

      const previous = queryClient.getQueryData<Transaction[]>(
        QUERY_KEY(userId),
      );

      const optimistic: Transaction = {
        id: `optimistic-${Date.now()}`,
        userId,
        amountPaise: input.amountPaise,
        merchant: input.merchant,
        categoryId: input.categoryId ?? null,
        type: input.type,
        note: input.note ?? null,
        createdAt: new Date(),
        syncedAt: null,
        isDeleted: false,
        upiRef: input.upiRef ?? null,
        upiVpa: input.upiVpa ?? null,
      };

      queryClient.setQueryData<Transaction[]>(QUERY_KEY(userId), (old) => [
        optimistic,
        ...(old ?? []),
      ]);

      return { previous };
    },

    onError: (_error, _variables, context) => {
      if (!userId || !context?.previous) return;
      queryClient.setQueryData<Transaction[]>(
        QUERY_KEY(userId),
        context.previous,
      );
    },

    onSettled: () => {
      if (!userId) return;
      queryClient.invalidateQueries({ queryKey: QUERY_KEY(userId) });
    },
  });

  const deleteMutation = useMutation({
    mutationFn: async (transactionId: string): Promise<void> => {
      if (!userId) throw new Error('Not authenticated');
      await db
        .update(transactions)
        .set({ isDeleted: true })
        .where(
          and(
            eq(transactions.id, transactionId),
            eq(transactions.userId, userId),
          ),
        );
    },

    onMutate: async (transactionId) => {
      if (!userId) return;
      await queryClient.cancelQueries({ queryKey: QUERY_KEY(userId) });
      const previous = queryClient.getQueryData<Transaction[]>(
        QUERY_KEY(userId),
      );
      queryClient.setQueryData<Transaction[]>(QUERY_KEY(userId), (old) =>
        (old ?? []).filter((t) => t.id !== transactionId),
      );
      return { previous };
    },

    onError: (_error, _variables, context) => {
      if (!userId || !context?.previous) return;
      queryClient.setQueryData<Transaction[]>(
        QUERY_KEY(userId),
        context.previous,
      );
    },

    onSettled: () => {
      if (!userId) return;
      queryClient.invalidateQueries({ queryKey: QUERY_KEY(userId) });
    },
  });

  return {
    transactions: query.data ?? [],
    isLoading: query.isLoading,
    isError: query.isError,
    error: query.error,
    addTransaction: addMutation.mutate,
    addTransactionAsync: addMutation.mutateAsync,
    deleteTransaction: deleteMutation.mutate,
    isAdding: addMutation.isPending,
    isDeleting: deleteMutation.isPending,
  };
}
```

---

## Debugging

**Drizzle `useLiveQuery` returns stale data after a mutation:** `useLiveQuery` only reacts to writes on the same `db` instance. If you're using two separate `openDatabaseSync` calls, they won't share change notifications. Keep one `db` export from `db/client.ts` and import it everywhere.

**`onMutate` fires but the optimistic update isn't showing:** Check that `cancelQueries` is awaited before you call `setQueryData`. Without the await, in-flight refetches can overwrite your optimistic value before the user sees it.

**SQLite migration fails on app upgrade:** Drizzle migrations are applied in order based on timestamp. If you manually edit a migration file after it's been applied to a device, the hash check fails. Never edit generated migration files — generate a new one instead.

**Zustand `onRehydrateStorage` not firing:** This callback only fires when the storage succeeds in returning data. If `SecureStore.getItemAsync` throws (device has no biometric enrolled, app is fresh install), the rehydration is skipped and `isLoading` stays `true`. Add a timeout or catch block:

```typescript
onRehydrateStorage: () => {
  return (state, error) => {
    if (error) {
      useAuthStore.getState().setLoading(false);
    } else {
      state?.setLoading(false);
    }
  };
},
```

**`formatPaise` throws "non-integer" in production:** A remote API returned an amount as `52.5` (a float) instead of `5250` (integer paise). The API contract is broken. Add a validation layer at the API boundary that calls `Math.round` and logs a warning before values enter the local store.

**TanStack Query cache is hydrating with wrong shape after a schema change:** Bump the `buster` string in `PersistQueryClientProvider`. The old cache is discarded and queries run fresh. Document the buster version in a comment explaining what changed.

---

## Checkpoint

1. Why does TanStack Query use `AppState` instead of `window focus` for triggering refetches on mobile? What `AppStateStatus` value should trigger the refetch, and which values should not?
2. The `useTransactions` hook's `queryKey` includes `userId`. Why is the user ID part of the key rather than just `['transactions']`?
3. Explain the three phases of an optimistic update in `addMutation`. What happens to the UI in each of `onMutate`, `onError`, and `onSettled`?
4. A user inputs `"1,00,000.50"` (one lakh rupees and fifty paise in Indian notation). What does `parsePaise("1,00,000.50")` return? Walk through the string cleaning and arithmetic.
5. Why is `amountPaise` stored as `INTEGER` in SQLite rather than `REAL`? What arithmetic error can occur when you store monetary values as floating-point in a database?
6. `expo-secure-store` is used instead of `AsyncStorage` for the auth token. What is the security difference between the two on iOS and Android respectively?
7. The `addTransaction` mutation validates `Number.isInteger(input.amountPaise)` before inserting. Where else in the data flow should this validation be enforced, and why is a single validation point insufficient?
8. The `buster` string in `PersistQueryClientProvider` busts the entire query cache. What is the cost of bumping it too aggressively (every release), and what is the cost of never bumping it when the data schema changes?
