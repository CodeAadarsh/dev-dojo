# Solution — 05 Secure Token Store

## src/tokenStore.ts

```typescript
import * as SecureStore from 'expo-secure-store';

const REFRESH_TOKEN_KEY = 'wealthpilot.refresh_token';

let _accessToken: string | null = null;

export async function saveTokens(accessToken: string, refreshToken: string): Promise<void> {
  _accessToken = accessToken;
  await SecureStore.setItemAsync(REFRESH_TOKEN_KEY, refreshToken);
}

export function getAccessToken(): string | null {
  return _accessToken;
}

export async function getRefreshToken(): Promise<string | null> {
  return SecureStore.getItemAsync(REFRESH_TOKEN_KEY);
}

export async function clearTokens(): Promise<void> {
  _accessToken = null;
  await SecureStore.deleteItemAsync(REFRESH_TOKEN_KEY);
}

export function isAccessTokenExpired(token: string): boolean {
  const parts = token.split('.');
  if (parts.length !== 3) return true;
  const payload = JSON.parse(Buffer.from(parts[1], 'base64').toString());
  return payload.exp * 1000 < Date.now();
}
```

## Why each decision was made

- `_accessToken` is a module-level variable so it survives across function calls within
  a single JS runtime but is never serialized to disk — lost on app restart, which is
  correct for a short-lived access token.
- `REFRESH_TOKEN_KEY` is a stable string so `clearTokens` deletes exactly what
  `saveTokens` wrote.
- `SecureStore.setItemAsync` maps to iOS Keychain and Android Keystore — both
  OS-encrypted at rest with hardware-backed keys on modern devices.
- `AsyncStorage` is intentionally never imported — it stores to unencrypted SQLite.
- Base64url padding is not needed because `Buffer.from(str, 'base64')` accepts
  unpadded strings on Node / React Native's Hermes.

Flag: `KUBE{secrets_live_in_the_keychain}`
