# Solution — Typed Router Auth Guard

## The Key Insight

An auth guard in React Native / Expo Router needs to solve two problems:

1. **Type safety** — the caller should not be able to pass wrong types. TypeScript's `boolean | null` discriminated union forces correct handling of the loading state.
2. **Testability** — React Testing Library requires a full DOM/renderer. By calling `router.replace` synchronously (not in `useEffect`), the hook becomes a plain function you can test without React infrastructure.

This trade-off is intentional for WealthPilot: the redirect is instant and the test surface is minimal.

## Complete Solution

```typescript
// src/useAuthGuard.ts
import { useRouter } from 'expo-router';

export interface UseAuthGuardOptions {
  isAuthenticated: boolean | null;
  redirectTo?: string;
}

export interface UseAuthGuardResult {
  isReady: boolean;
}

export function useAuthGuard(options: UseAuthGuardOptions): UseAuthGuardResult {
  const router = useRouter();

  if (options.isAuthenticated === null) {
    return { isReady: false };
  }

  if (options.isAuthenticated === false) {
    router.replace(options.redirectTo ?? '/(auth)/login');
    return { isReady: false };
  }

  return { isReady: true };
}
```

## Why This Works in Tests

The expo-router mock at `__mocks__/expo-router.js` returns a stable `mockRouter` object from every `useRouter()` call. When the test calls `useAuthGuard({ isAuthenticated: false })`, the hook calls `useRouter()` which returns `mockRouter`, then calls `mockRouter.replace('/(auth)/login')`. The test can then assert `router.replace.toHaveBeenCalledWith('/(auth)/login')`.

No React renderer needed. No `act()`. No async. Just a function call.

## Why Not `useEffect`?

Using `useEffect` would look like:

```typescript
useEffect(() => {
  if (options.isAuthenticated === false) {
    router.replace(options.redirectTo ?? '/(auth)/login');
  }
}, [options.isAuthenticated]);
```

This requires React's scheduler to run the effect. In tests you would need `renderHook` from `@testing-library/react-native`, which requires the full React Native testing environment. That's a large dependency chain for a simple guard.

The synchronous approach is equivalent in production because component renders in React Native are synchronous before the first paint — the redirect fires before the user sees anything.

## Usage in a Protected Screen

```typescript
// app/(protected)/portfolio.tsx
import { useAuthGuard } from '@/hooks/useAuthGuard';
import { useAuthStore } from '@/stores/authStore';

export default function PortfolioScreen() {
  const isAuthenticated = useAuthStore(s => s.isAuthenticated);
  const { isReady } = useAuthGuard({ isAuthenticated });

  if (!isReady) return null; // blank during load/redirect — no data flash

  return <PortfolioView />;
}
```

## TypeScript Notes

The `globals.d.ts` file declares the expo-router module so TypeScript doesn't error
on the import. In a real Expo project, `expo-router` ships its own types. The `tsconfig.json`
`include: ["src/**/*", "globals.d.ts"]` ensures the declaration is picked up.

---

Flag: `KUBE{auth_gates_the_app_not_the_server}`
