# WealthPilot — Ticket WP-412: Secure Token Storage

**Incident:** A security audit found that WealthPilot's staging build was logging
`AsyncStorage` writes in Flipper. The refresh token appeared in plaintext in the
`@react-native-community/async-storage` debug panel. The access token was also
persisted to disk across restarts — both are now security regressions.

**Fix required:** Implement `src/tokenStore.ts` that separates token storage tiers:

| Token | Storage | Why |
|-------|---------|-----|
| Access token | Module-level memory variable | Short-lived; never touches disk |
| Refresh token | `expo-secure-store` (Keychain/Keystore) | Long-lived; OS-encrypted at rest |

---

## API to implement

```ts
// file: src/tokenStore.ts
export function saveTokens(accessToken: string, refreshToken: string): Promise<void>
export function getAccessToken(): string | null
export function getRefreshToken(): Promise<string | null>
export function clearTokens(): Promise<void>
export function isAccessTokenExpired(token: string): boolean
```

### Rules

1. `saveTokens` — store `refreshToken` via `SecureStore.setItemAsync`, keep
   `accessToken` in a module-level variable only. **Never** call
   `AsyncStorage.setItem` or any variant.
2. `getAccessToken` — returns the in-memory variable; `null` before first save or
   after `clearTokens`.
3. `getRefreshToken` — calls `SecureStore.getItemAsync` and returns the value.
4. `clearTokens` — nulls the in-memory variable **and** calls
   `SecureStore.deleteItemAsync` for the refresh token key.
5. `isAccessTokenExpired(token)` — decode the JWT payload (middle segment, base64url)
   with `Buffer.from(parts[1], 'base64').toString()`, parse as JSON, compare
   `exp * 1000 < Date.now()`. Returns `true` if expired.

---

## Verify conditions (checked by `verify.sh`)

1. After `saveTokens(access, refresh)`, `SecureStore.setItemAsync` is called with a
   key that includes `'refresh'` or `'token'` and the exact refresh token string.
2. After `saveTokens`, `AsyncStorage.setItem` is **never** called.
3. `getAccessToken()` returns the access token string after `saveTokens`.
4. `getAccessToken()` returns `null` before any save (or after `clearTokens`).
5. `await getRefreshToken()` returns the refresh token string.
6. After `clearTokens()`, `getAccessToken()` returns `null` and
   `SecureStore.deleteItemAsync` was called.
7. `isAccessTokenExpired` returns `true` for a JWT with `exp` 60 s in the past.
8. `isAccessTokenExpired` returns `false` for a JWT with `exp` 60 s in the future.
