# Challenge 2 — Typed Router Auth Guard

## The Ticket

> **WealthPilot / Mobile · Issue #89 — Auth guard crashes on fast navigation**
>
> Reported by @mobile-lead:
>
> "On cold launch, users who tap a deep link before the auth state resolves land on the
> portfolio screen for half a second before getting bounced to login. That's a data flash.
>
> We need a `useAuthGuard` hook that every protected screen calls. Rules:
>
> 1. While auth is loading (`isAuthenticated === null`), the screen renders nothing (isReady: false).
> 2. If unauthenticated, immediately redirect to `/(auth)/login` (or a custom path) and return isReady: false.
> 3. If authenticated, return isReady: true and do nothing else.
>
> This must be fully typed — the caller should get a compile error if they pass a string where
> boolean | null is expected. And it must work with Expo Router's `useRouter().replace()`."

---

## The Module: `src/useAuthGuard.ts`

Export these types and function:

```typescript
export interface UseAuthGuardOptions {
  isAuthenticated: boolean | null; // null = auth state loading
  redirectTo?: string;             // defaults to '/(auth)/login'
}

export interface UseAuthGuardResult {
  isReady: boolean;
}

export function useAuthGuard(options: UseAuthGuardOptions): UseAuthGuardResult
```

### Behaviour

| `isAuthenticated` | `isReady` | side-effect |
|-------------------|-----------|-------------|
| `null`            | `false`   | none |
| `true`            | `true`    | none |
| `false`           | `false`   | `router.replace(redirectTo ?? '/(auth)/login')` |

The hook calls `useRouter()` from `expo-router` to get the router instance, then calls
`router.replace(path)` synchronously (not inside `useEffect`) so tests can verify it
without React's scheduler.

---

## Setup

```bash
bash setup.sh
cd ~/.kube-dojo-work/course-48/02-typed-router-guard
```

The setup creates:
- `src/useAuthGuard.ts` — stub (throws "implement me")
- `__mocks__/expo-router.js` — Jest mock for expo-router
- `globals.d.ts` — TypeScript module declaration for expo-router
- `__tests__/useAuthGuard.test.ts` — sample tests

Edit `src/useAuthGuard.ts`. Run sample tests:

```bash
npm test
```

---

## Verification

```bash
bash verify.sh
```

The verifier runs `npx tsc --noEmit` first, then a hidden Jest suite. Both must pass.

Hidden tests check:
1. `isAuthenticated: true` → `{ isReady: true }`, `router.replace` NOT called
2. `isAuthenticated: false` → `{ isReady: false }`, `router.replace('/(auth)/login')` called
3. `isAuthenticated: false, redirectTo: '/(auth)/welcome'` → `router.replace('/(auth)/welcome')` called
4. `isAuthenticated: null` → `{ isReady: false }`, `router.replace` NOT called
5. `npx tsc --noEmit` exits 0

---

## Checklist

- [ ] Returns `{ isReady: false }` when `isAuthenticated` is `null`
- [ ] Returns `{ isReady: true }` when `isAuthenticated` is `true`
- [ ] Returns `{ isReady: false }` and calls `router.replace` when `isAuthenticated` is `false`
- [ ] Uses `redirectTo ?? '/(auth)/login'` as the default redirect path
- [ ] TypeScript strict mode: no `any` escape hatches
- [ ] `npx tsc --noEmit` passes cleanly
