# Auth and Push Notifications

Authentication on mobile is structurally different from web — no HttpOnly cookies, no server-side session, and a threat model where the binary itself is in attacker hands. This module implements PKCE OAuth for WealthPilot, token refresh with race-condition safety, and push notifications that drive users back to the right transaction screen.

## Why Mobile Auth Differs from Web

In a Next.js app, the standard pattern is:

```
Login form → POST /api/auth/login → server sets HttpOnly cookie → all subsequent requests carry cookie automatically
```

The cookie is HttpOnly so JavaScript can't read it, stored securely by the browser, and scoped to the domain. It's the reason most web OAuth implementations work without storing tokens explicitly.

**On mobile, none of this exists.** React Native doesn't have a browser cookie jar. Tokens must be stored explicitly in SecureStore. The implications:

1. **No client secrets in the binary.** An OAuth client secret embedded in an APK is trivially extractable with `apktool`. Anyone can decompile a React Native bundle and grep for strings. The mobile app is a *public client* by definition.

2. **PKCE is mandatory.** PKCE (Proof Key for Code Exchange, RFC 7636) prevents authorization code interception attacks. Without a client secret, any app that intercepts the authorization code can exchange it for tokens. PKCE ties the code to a secret that only your app knows at exchange time.

3. **The redirect goes to your app scheme, not `localhost`.** `promptAsync` opens the system browser. On success, the OAuth server redirects to `wealthpilot://auth/callback?code=...`. The OS routes this URL to your app via deep linking.

PKCE flow:
1. Generate a random `code_verifier` (43–128 chars, cryptographically random)
2. Compute `code_challenge = BASE64URL(SHA256(code_verifier))`
3. Include `code_challenge` and `code_challenge_method=S256` in the authorization URL
4. User authenticates, server redirects to your app with `code`
5. Exchange `code` + `code_verifier` for tokens — server verifies `SHA256(verifier) == challenge`

## expo-auth-session + PKCE

`expo-auth-session` handles the cryptographic heavy lifting and the browser → app redirect dance.

```typescript
// hooks/useAuth.ts
import { useEffect, useCallback } from 'react';
import * as AuthSession from 'expo-auth-session';
import * as WebBrowser from 'expo-web-browser';
import { useLocalSearchParams, router } from 'expo-router';
import { saveTokens, clearTokens, hydrateAccessToken, hasTokens } from '@/services/TokenStore';

WebBrowser.maybeCompleteAuthSession();

const DISCOVERY: AuthSession.DiscoveryDocument = {
  authorizationEndpoint: 'https://auth.wealthpilot.in/oauth/authorize',
  tokenEndpoint: 'https://auth.wealthpilot.in/oauth/token',
  revocationEndpoint: 'https://auth.wealthpilot.in/oauth/revoke',
};

const CLIENT_ID = 'wealthpilot-mobile';

type AuthResult =
  | { success: true }
  | { success: false; error: string };

export function useAuth() {
  const redirectUri = AuthSession.makeRedirectUri({
    scheme: 'wealthpilot',
    path: 'auth/callback',
  });

  const [request, response, promptAsync] = AuthSession.useAuthRequest(
    {
      clientId: CLIENT_ID,
      scopes: ['openid', 'profile', 'transactions:read', 'accounts:read'],
      redirectUri,
      usePKCE: true,
      responseType: AuthSession.ResponseType.Code,
      extraParams: {
        audience: 'https://api.wealthpilot.in',
      },
    },
    DISCOVERY
  );

  const params = useLocalSearchParams<{ code?: string; state?: string; error?: string }>();

  useEffect(() => {
    async function handleCallback() {
      if (!params.code || !request?.codeVerifier) return;

      try {
        const tokenResponse = await AuthSession.exchangeCodeAsync(
          {
            clientId: CLIENT_ID,
            code: params.code,
            redirectUri,
            extraParams: {
              code_verifier: request.codeVerifier,
            },
          },
          DISCOVERY
        );

        await saveTokens(
          tokenResponse.accessToken,
          tokenResponse.refreshToken ?? ''
        );

        router.replace('/(tabs)/dashboard');
      } catch (err) {
        console.error('[useAuth] Token exchange failed:', err);
        router.replace('/login?error=exchange_failed');
      }
    }

    handleCallback();
  }, [params.code, request?.codeVerifier, redirectUri]);

  const login = useCallback(async (): Promise<AuthResult> => {
    if (!request) {
      return { success: false, error: 'Auth request not ready' };
    }

    const result = await promptAsync();

    if (result.type === 'success') {
      return { success: true };
    }

    if (result.type === 'cancel' || result.type === 'dismiss') {
      return { success: false, error: 'cancelled' };
    }

    return {
      success: false,
      error: result.type === 'error' ? result.error?.message ?? 'unknown' : result.type,
    };
  }, [request, promptAsync]);

  const logout = useCallback(async () => {
    await clearTokens();
    router.replace('/login');
  }, []);

  const checkSession = useCallback(async (): Promise<boolean> => {
    return hasTokens();
  }, []);

  return { login, logout, checkSession, isReady: request !== null };
}
```

`WebBrowser.maybeCompleteAuthSession()` must be called at the top level of the callback screen (or in `app/_layout.tsx`). It signals to the in-app browser that the redirect was handled.

## Token Refresh

Access tokens expire. When a request returns 401, you need to silently refresh using the refresh token and retry the original request.

The race condition: if three requests fire simultaneously and all hit 401 at the same time, without coordination you'd fire three concurrent refresh requests. The first succeeds; the second invalidates the tokens issued by the first; the third fails. All three original requests fail despite having a valid refresh token.

The fix: a singleton refresh promise. If a refresh is already in flight, new 401 handlers wait for that same promise.

```typescript
// services/apiClient.ts
import { getAccessToken, getRefreshToken, saveTokens, clearTokens } from '@/services/TokenStore';
import { router } from 'expo-router';

const BASE_URL = 'https://api.wealthpilot.in';

let refreshPromise: Promise<string> | null = null;

async function refreshAccessToken(): Promise<string> {
  if (refreshPromise) return refreshPromise;

  refreshPromise = (async () => {
    const refreshToken = await getRefreshToken();
    if (!refreshToken) throw new Error('No refresh token');

    const response = await fetch(`${BASE_URL}/auth/refresh`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ refresh_token: refreshToken }),
    });

    if (!response.ok) {
      await clearTokens();
      throw new Error('Refresh failed');
    }

    const data = (await response.json()) as {
      access_token: string;
      refresh_token: string;
    };

    await saveTokens(data.access_token, data.refresh_token);
    return data.access_token;
  })().finally(() => {
    refreshPromise = null;
  });

  return refreshPromise;
}

export async function apiFetch<T>(
  path: string,
  init?: RequestInit
): Promise<T> {
  const accessToken = getAccessToken();

  const makeRequest = (token: string | null) =>
    fetch(`${BASE_URL}${path}`, {
      ...init,
      headers: {
        'Content-Type': 'application/json',
        ...(token ? { Authorization: `Bearer ${token}` } : {}),
        ...init?.headers,
      },
    });

  let response = await makeRequest(accessToken);

  if (response.status === 401) {
    try {
      const newToken = await refreshAccessToken();
      response = await makeRequest(newToken);
    } catch {
      router.replace('/login?error=session_expired');
      throw new Error('Session expired');
    }
  }

  if (!response.ok) {
    const errorBody = await response.text();
    throw new Error(`${response.status}: ${errorBody}`);
  }

  return response.json() as Promise<T>;
}
```

## Expo Router + OAuth Redirect

The redirect from the system browser arrives as a deep link: `wealthpilot://auth/callback?code=abc&state=xyz`. Expo Router treats this as a navigation to `app/auth/callback.tsx`.

```
app/
  auth/
    callback.tsx   ← handles wealthpilot://auth/callback
  (tabs)/
    dashboard.tsx
  login.tsx
```

```tsx
// app/auth/callback.tsx
import { useEffect } from 'react';
import { View, ActivityIndicator, StyleSheet } from 'react-native';
import * as WebBrowser from 'expo-web-browser';
import { useAuth } from '@/hooks/useAuth';

WebBrowser.maybeCompleteAuthSession();

export default function AuthCallback() {
  useAuth();

  return (
    <View style={styles.container}>
      <ActivityIndicator size="large" color="#3B82F6" />
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, justifyContent: 'center', alignItems: 'center', backgroundColor: '#0F172A' },
});
```

The `useAuth` hook's `useEffect` reads `useLocalSearchParams()` to pick up the `code` parameter and handles the exchange. The screen just shows a spinner.

## Push Notifications

Push notifications on mobile go through platform gateways:
- **iOS**: APNs (Apple Push Notification service)
- **Android**: FCM (Firebase Cloud Messaging)

Expo provides a unified push gateway that forwards to both. For production apps: Expo's push gateway is fine for getting started, but at scale (> 100k MAU) you'll want to send directly to APNs/FCM.

```typescript
// services/notifications.ts
import * as Notifications from 'expo-notifications';
import { Platform } from 'react-native';
import Constants from 'expo-constants';
import { router } from 'expo-router';
import { apiFetch } from '@/services/apiClient';

Notifications.setNotificationHandler({
  handleNotification: async () => ({
    shouldShowAlert: true,
    shouldPlaySound: true,
    shouldSetBadge: true,
    shouldShowBanner: true,
    shouldShowList: true,
  }),
});

type PushTokenRegistration = {
  token: string;
  platform: 'ios' | 'android';
};

export async function registerForPushNotifications(): Promise<string | null> {
  if (Platform.OS === 'web') return null;

  const { status: existingStatus } = await Notifications.getPermissionsAsync();
  let finalStatus = existingStatus;

  if (existingStatus !== 'granted') {
    const { status } = await Notifications.requestPermissionsAsync({
      ios: {
        allowAlert: true,
        allowBadge: true,
        allowSound: true,
        allowAnnouncements: false,
      },
    });
    finalStatus = status;
  }

  if (finalStatus !== 'granted') {
    return null;
  }

  const projectId = Constants.expoConfig?.extra?.eas?.projectId;
  if (!projectId) {
    throw new Error('EAS projectId not found in app.config.ts extra.eas.projectId');
  }

  const { data: expoPushToken } = await Notifications.getExpoPushTokenAsync({ projectId });

  if (Platform.OS === 'android') {
    await Notifications.setNotificationChannelAsync('transactions', {
      name: 'Transaction Alerts',
      importance: Notifications.AndroidImportance.HIGH,
      vibrationPattern: [0, 250, 250, 250],
      lightColor: '#3B82F6',
      sound: 'default',
    });
  }

  await apiFetch<void>('/users/push-token', {
    method: 'POST',
    body: JSON.stringify({
      token: expoPushToken,
      platform: Platform.OS,
    } satisfies PushTokenRegistration),
  });

  return expoPushToken;
}
```

## NotificationSetup Component

Mount this in `app/_layout.tsx` after the user is authenticated. It registers the token and sets up navigation handlers for notification taps.

```tsx
// components/NotificationSetup.tsx
import { useEffect, useRef } from 'react';
import * as Notifications from 'expo-notifications';
import { router } from 'expo-router';
import { registerForPushNotifications } from '@/services/notifications';

type TransactionNotificationData = {
  type: 'transaction';
  transactionId: string;
  accountId: string;
};

type BudgetNotificationData = {
  type: 'budget_alert';
  categoryId: string;
  spentPaise: number;
  limitPaise: number;
};

type NotificationData = TransactionNotificationData | BudgetNotificationData;

function handleNotificationResponse(response: Notifications.NotificationResponse) {
  const data = response.notification.request.content.data as NotificationData;

  if (data.type === 'transaction') {
    router.push(`/(tabs)/transactions/${data.transactionId}`);
    return;
  }

  if (data.type === 'budget_alert') {
    router.push(`/(tabs)/budget?categoryId=${data.categoryId}`);
  }
}

export function NotificationSetup() {
  const notificationListener = useRef<Notifications.EventSubscription | null>(null);
  const responseListener = useRef<Notifications.EventSubscription | null>(null);

  useEffect(() => {
    registerForPushNotifications().catch((err) => {
      console.warn('[NotificationSetup] Registration failed:', err);
    });

    notificationListener.current = Notifications.addNotificationReceivedListener(
      (notification) => {
        // App is in foreground: notification arrived but user didn't tap it.
        // The setNotificationHandler above controls whether to show a banner.
        // Here we could refresh the transaction list:
        const data = notification.request.content.data as NotificationData;
        if (data.type === 'transaction') {
          // queryClient.invalidateQueries({ queryKey: ['transactions'] });
          // Pass queryClient via context or use a global ref if needed.
        }
      }
    );

    responseListener.current = Notifications.addNotificationResponseReceivedListener(
      handleNotificationResponse
    );

    Notifications.getLastNotificationResponseAsync().then((response) => {
      if (response) {
        handleNotificationResponse(response);
      }
    });

    return () => {
      notificationListener.current?.remove();
      responseListener.current?.remove();
    };
  }, []);

  return null;
}
```

`addNotificationReceivedListener` fires when the app is **in the foreground** and receives a notification. `addNotificationResponseReceivedListener` fires when the user **taps** the notification (from foreground, background, or killed state).

`getLastNotificationResponseAsync()` handles the **cold start** case: app was killed, user tapped a notification, app launched. The response is available immediately on mount.

## WealthPilot Push Flow

Backend emits a notification for every significant transaction:

```
UPI debit detected by account aggregator
→ POST https://api.wealthpilot.in/webhooks/transaction
→ backend saves transaction to DB
→ backend sends via Expo Push API:
  {
    "to": "ExponentPushToken[xxxxx]",
    "title": "UPI Debit",
    "body": "₹2,500 at Swiggy",
    "data": {
      "type": "transaction",
      "transactionId": "txn_abc123",
      "accountId": "acc_hdfc_savings"
    },
    "channelId": "transactions"
  }
→ Expo gateway forwards to APNs/FCM
→ notification appears on user's iPhone
→ user taps → app opens → router.push('/(tabs)/transactions/txn_abc123')
```

The `body` text uses `₹` with the rupee amount. Amounts are stored as paise; format before displaying:

```typescript
function formatNotificationAmount(paise: number): string {
  const rupees = paise / 100;
  return new Intl.NumberFormat('en-IN', {
    style: 'currency',
    currency: 'INR',
    minimumFractionDigits: rupees % 1 === 0 ? 0 : 2,
  }).format(rupees);
}
```

## Debugging

**Push token is null in development.** `Notifications.getExpoPushTokenAsync` only works on physical devices or EAS builds. It fails in Expo Go and in simulators without a valid APNs certificate. For local development, test the notification tap logic by calling `Notifications.scheduleNotificationAsync` with a trigger of 1 second.

**iOS: notifications not appearing even after permission granted.** Check `setNotificationHandler` is called at the module level (outside any component), not inside a `useEffect`. If it's not registered before a notification arrives, iOS discards it silently.

**Android: notifications silently dropped.** Android 13+ requires the `POST_NOTIFICATIONS` runtime permission (`Notifications.requestPermissionsAsync` handles this). Also check the notification channel — if the channel doesn't exist, the notification is silently dropped on Android 8+. Create channels before sending.

**OAuth redirect not working in Expo Go.** Expo Go uses `exp://` as its scheme, not your custom scheme (`wealthpilot://`). `makeRedirectUri` returns different values in Expo Go vs production. The OAuth server must whitelist both redirect URIs during development. Use `AuthSession.makeRedirectUri({ scheme: 'wealthpilot', path: 'auth/callback' })` and also whitelist `exp://localhost:8081/--/auth/callback`.

**Token refresh loop.** If `saveTokens` is not persisting correctly and `getAccessToken()` always returns `null`, you'll get infinite 401 → refresh cycles. Add a `console.log` in `refreshAccessToken` to confirm it fires only once per 401 wave, not once per request.

**`maybeCompleteAuthSession` must be on the callback screen.** This call signals to the in-app browser that authentication is complete and it can close. Missing it means the system browser stays open after the OAuth redirect, leaving the user looking at the browser rather than your app.

## Checkpoint

1. Why is PKCE mandatory for mobile OAuth clients but optional for web apps with a backend? What attack does PKCE prevent?

2. The `refreshAccessToken` function uses a module-level singleton promise (`refreshPromise`). Without this pattern, what happens when three API requests all receive 401 simultaneously?

3. `AuthSession.makeRedirectUri` returns different URLs in Expo Go vs production. How does this affect your OAuth server configuration during development?

4. `addNotificationReceivedListener` vs `addNotificationResponseReceivedListener` — when does each fire? Give a scenario where you need both.

5. `getLastNotificationResponseAsync` is called on mount. What case does this handle that the response listener alone would miss?

6. Why does `registerForPushNotifications` throw an error if `Constants.expoConfig?.extra?.eas?.projectId` is undefined? What specific failure would occur at runtime without this check?

7. The notification handler sets `shouldShowAlert: true`. When does this matter? When does it NOT matter?

8. WealthPilot's backend sends the transaction amount in paise in the notification `data` payload but formats it as `₹2,500` in the notification body. What's the advantage of including the raw paise value in the data payload alongside the formatted string?
