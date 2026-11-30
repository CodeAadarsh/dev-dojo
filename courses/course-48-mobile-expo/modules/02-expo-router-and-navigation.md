# Expo Router and Navigation

> **Module 02 · Course 48** — You already know Next.js App Router: `app/page.tsx` is a route, `app/layout.tsx` wraps it, `[id]` is a dynamic segment. Expo Router is the same idea compiled down to native navigation stacks. This module maps every App Router concept to its mobile equivalent — and covers the gaps where the analogy runs out.

---

## The File Convention Table

Expo Router uses the same directory-as-route mental model as Next.js App Router. The differences are surface-level:

| Next.js App Router | Expo Router | What it does |
|---|---|---|
| `app/layout.tsx` | `app/_layout.tsx` | Wraps child routes with a navigator or provider |
| `app/page.tsx` | `app/index.tsx` | The route rendered at this path |
| `app/(group)/layout.tsx` | `app/(group)/_layout.tsx` | Route group with shared layout (no path segment) |
| `app/[id]/page.tsx` | `app/[id].tsx` | Dynamic segment |
| `app/[...slug]/page.tsx` | `app/[...slug].tsx` | Catch-all segment |
| `app/not-found.tsx` | `app/+not-found.tsx` | Unmatched route handler |
| `redirect()` from `next/navigation` | `<Redirect href="..." />` from `expo-router` | Programmatic redirect at render time |
| `useRouter()` from `next/navigation` | `router` from `expo-router` | Imperative navigation |
| `useParams()` | `useLocalSearchParams()` | Read dynamic segment values |
| `useSearchParams()` | `useGlobalSearchParams()` | Read query string params |

The critical difference: in Next.js, `layout.tsx` renders a React subtree around `{children}`. In Expo Router, `_layout.tsx` renders a **navigator** — a `Stack`, `Tabs`, or `Drawer` from React Navigation. The navigator owns the native transition animations. If your `_layout.tsx` does not render a navigator, Expo Router throws at startup.

---

## Stack + Tabs Architecture

WealthPilot has two top-level route groups:

```
app/
├── _layout.tsx                   ← root layout: QueryClient, GestureHandler, fonts
├── (auth)/
│   ├── _layout.tsx               ← Stack navigator, no header
│   ├── login.tsx
│   └── signup.tsx
└── (app)/
    ├── _layout.tsx               ← auth guard: redirect to /(auth)/login if not authed
    ├── (tabs)/
    │   ├── _layout.tsx           ← Tabs navigator: Dashboard, Transactions, Profile
    │   ├── index.tsx             ← tab: Dashboard
    │   ├── transactions.tsx      ← tab: Transactions
    │   └── profile.tsx           ← tab: Profile
    ├── transaction/
    │   └── [id].tsx              ← full-screen transaction detail (pushed onto stack)
    └── add-transaction.tsx       ← modal sheet
```

The route hierarchy translates directly to navigator nesting. `(app)/_layout.tsx` renders a `Stack`. Inside that Stack, one screen is `(tabs)` — which renders a `Tabs` navigator. The `transaction/[id].tsx` and `add-transaction.tsx` are Stack screens that push on top of the tabs.

This is exactly how Next.js route groups work — `(auth)` and `(app)` are grouping wrappers that don't appear in the URL path.

---

## Typed Routes

Enable typed routes in `app.config.ts`:

```json
"experiments": { "typedRoutes": true }
```

Expo Router generates a `expo-router/types` declaration file containing a union of all your route strings. The `Href<T>` type parameter enforces that you pass a valid route:

```typescript
import { Link, router, Href } from 'expo-router';

// Compile-time error if '/(app)/transactions' is not a known route
<Link href="/(app)/(tabs)/transactions">View transactions</Link>

// Imperative navigation with type safety
router.push({ pathname: '/transaction/[id]', params: { id: txn.id } });

// Programmatic navigation with replace (like router.replace in Next.js)
router.replace('/(auth)/login');

// Back navigation
router.back();

// Dismiss a modal
router.dismiss();
```

The `useLocalSearchParams` hook is typed against your route's `[param]` segments:

```typescript
import { useLocalSearchParams } from 'expo-router';

export default function TransactionDetail() {
  const { id } = useLocalSearchParams<{ id: string }>();
  // id is string | string[] without the generic; the generic constrains it
}
```

---

## Auth-Gated Routes

The auth guard pattern in Expo Router is a `useEffect` + `router.replace` in the `(app)/_layout.tsx`. The key: you must render the navigator before redirecting — Expo Router does not support returning `null` from a `_layout.tsx` that owns a navigator.

The `Redirect` component is for static, render-time redirects (no hook needed). `router.replace` is for async redirects where you need to wait for auth state to resolve.

The auth state lives in Zustand (see Module 04). The layout subscribes to it, and as soon as `isAuthenticated` becomes `false` (logout, token expiry), the guard fires.

---

## Deep Linking

Deep linking on mobile is the equivalent of handling an incoming URL on a web server. There are two variants:

**Custom scheme** (`wealthpilot://`): Works on both platforms, but users see the ugly scheme URL. Used for internal app-to-app links (e.g., a UPI payment app calling back into WealthPilot).

**Universal Links / App Links** (iOS / Android): The OS intercepts `https://wealthpilot.app/link/...` and opens your app instead of Safari/Chrome. Requires a verified association file hosted at `/.well-known/apple-app-site-association` (iOS) or `/.well-known/assetlinks.json` (Android).

Expo Router handles both automatically if you configure them in `app.config.ts` (see Module 01). The URL is parsed against your file-based route tree, so `wealthpilot://transaction/abc123` opens `app/transaction/[id].tsx` with `id = 'abc123'`.

```typescript
import * as Linking from 'expo-linking';
import { useEffect } from 'react';
import { router } from 'expo-router';

// Programmatically open a UPI payment link and return to the app
async function openUpiPayment(upiUri: string) {
  const supported = await Linking.canOpenURL(upiUri);
  if (!supported) {
    throw new Error('No UPI app installed');
  }
  await Linking.openURL(upiUri);
}

// Handle the deep link when the app is foregrounded from UPI callback
function useUpiCallback() {
  useEffect(() => {
    const subscription = Linking.addEventListener('url', ({ url }) => {
      const parsed = Linking.parse(url);
      if (parsed.path?.startsWith('upi-callback')) {
        router.push({
          pathname: '/upi-result',
          params: { status: parsed.queryParams?.Status ?? 'UNKNOWN' },
        });
      }
    });
    return () => subscription.remove();
  }, []);
}
```

---

## Code Snippet 1 — `app/(app)/(tabs)/_layout.tsx`

```typescript
import { Tabs } from 'expo-router';
import { Platform } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import {
  Home,
  ArrowLeftRight,
  User,
} from 'lucide-react-native';

type TabIconProps = {
  color: string;
  size: number;
};

function DashboardIcon({ color, size }: TabIconProps) {
  return <Home color={color} size={size} strokeWidth={1.75} />;
}

function TransactionsIcon({ color, size }: TabIconProps) {
  return <ArrowLeftRight color={color} size={size} strokeWidth={1.75} />;
}

function ProfileIcon({ color, size }: TabIconProps) {
  return <User color={color} size={size} strokeWidth={1.75} />;
}

export default function TabsLayout() {
  const insets = useSafeAreaInsets();

  return (
    <Tabs
      screenOptions={{
        headerShown: false,
        tabBarActiveTintColor: '#6366f1',
        tabBarInactiveTintColor: '#64748b',
        tabBarStyle: {
          backgroundColor: '#0f172a',
          borderTopColor: '#1e293b',
          borderTopWidth: 1,
          paddingBottom: Platform.OS === 'ios' ? insets.bottom : 8,
          paddingTop: 8,
          height: Platform.OS === 'ios' ? 60 + insets.bottom : 64,
        },
        tabBarLabelStyle: {
          fontFamily: 'Inter-Medium',
          fontSize: 11,
          marginTop: 2,
        },
      }}
    >
      <Tabs.Screen
        name="index"
        options={{
          title: 'Dashboard',
          tabBarIcon: DashboardIcon,
        }}
      />
      <Tabs.Screen
        name="transactions"
        options={{
          title: 'Transactions',
          tabBarIcon: TransactionsIcon,
        }}
      />
      <Tabs.Screen
        name="profile"
        options={{
          title: 'Profile',
          tabBarIcon: ProfileIcon,
        }}
      />
    </Tabs>
  );
}
```

---

## Code Snippet 2 — `app/(app)/_layout.tsx`

```typescript
import { useEffect } from 'react';
import { Stack, router, Redirect } from 'expo-router';
import { ActivityIndicator, View } from 'react-native';
import { useAuthStore } from '../../store/auth-store';

export default function AppLayout() {
  const { isAuthenticated, isLoading, token } = useAuthStore();

  useEffect(() => {
    if (isLoading) return;
    if (!isAuthenticated || !token) {
      router.replace('/(auth)/login');
    }
  }, [isAuthenticated, isLoading, token]);

  if (isLoading) {
    return (
      <View style={{ flex: 1, justifyContent: 'center', alignItems: 'center', backgroundColor: '#0f172a' }}>
        <ActivityIndicator size="large" color="#6366f1" />
      </View>
    );
  }

  if (!isAuthenticated) {
    return <Redirect href="/(auth)/login" />;
  }

  return (
    <Stack
      screenOptions={{
        headerShown: false,
        contentStyle: { backgroundColor: '#0f172a' },
        animation: 'slide_from_right',
      }}
    >
      <Stack.Screen
        name="(tabs)"
        options={{ headerShown: false }}
      />
      <Stack.Screen
        name="transaction/[id]"
        options={{
          headerShown: true,
          headerTitle: 'Transaction Details',
          headerBackTitle: 'Back',
          headerStyle: { backgroundColor: '#0f172a' },
          headerTintColor: '#f8fafc',
          headerTitleStyle: { fontFamily: 'Inter-SemiBold' },
          animation: 'slide_from_right',
        }}
      />
      <Stack.Screen
        name="add-transaction"
        options={{
          presentation: 'modal',
          headerShown: true,
          headerTitle: 'Add Transaction',
          headerStyle: { backgroundColor: '#1e293b' },
          headerTintColor: '#f8fafc',
          headerTitleStyle: { fontFamily: 'Inter-SemiBold' },
          animation: 'slide_from_bottom',
        }}
      />
    </Stack>
  );
}
```

---

## Debugging

**`Error: No route named "(app)" exists in nested children`:** Expo Router builds its route tree from the file system at startup. If you create a new directory, Metro needs to reload. Stop the server (`Ctrl+C`), run `npx expo start --clear` to wipe the Metro cache, and restart.

**`useLocalSearchParams` returns undefined for a param that's in the URL:** The hook only works inside a component rendered by a route that owns that segment. Calling `useLocalSearchParams` from a component in `(app)/_layout.tsx` will not see `id` from `transaction/[id].tsx`. Move the call to the screen component itself.

**Back button on Android exits the app instead of going back:** The gesture navigation model on Android uses the system back gesture. If your Stack navigator has only one screen in its history, back closes the app. This is correct behavior. If you want to prevent it, use `BackHandler` from `react-native` to intercept the hardware back press.

**Deep link URL is not opening the app on iOS Simulator:** iOS Simulator doesn't handle Universal Links. Test custom-scheme links instead: `xcrun simctl openurl booted "wealthpilot://transaction/abc123"`.

**`Redirect` renders but the app shows a blank screen briefly:** The `Redirect` component renders nothing and fires navigation in a `useEffect`. The blank flash is the route being destroyed before the new one mounts. Fix: show a loading spinner while `isLoading` is true so the redirect only fires after auth state is confirmed.

---

## Checkpoint

1. What is the mobile equivalent of a Next.js route group that shares a layout but adds no URL segment? Give the directory naming convention.
2. In Expo Router, why must `_layout.tsx` always render a navigator component (Stack, Tabs, Drawer) rather than returning `null` when the user is unauthenticated?
3. Explain the difference between `useLocalSearchParams` and `useGlobalSearchParams`. When would you use the global variant?
4. What two files must be hosted on your web domain to make Universal Links work on iOS and App Links work on Android? What is the purpose of each?
5. In the `TabsLayout` snippet, `paddingBottom` is computed differently for iOS and Android. Why? What problem does it solve?
6. The auth guard uses both `<Redirect>` and `router.replace`. Explain when each fires and why both are present rather than just one.
7. How does `router.push` differ from `router.replace` in terms of the native navigation stack? In what WealthPilot scenario would you use `replace` over `push`?
8. `typedRoutes: true` generates types for route strings. What happens at compile time if you write `router.push('/nonexistent')` with typed routes enabled?
