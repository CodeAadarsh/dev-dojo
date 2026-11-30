# Native Capabilities and Security

WealthPilot stores account balances, transaction history, bank names, and authentication tokens — data that is valuable to attackers and regulated by compliance frameworks. Getting security wrong here isn't a UX bug; it's a data breach. This module covers the iOS Keychain, Android Keystore, biometric auth, and the permissions model, all through the lens of a financial app.

## The WealthPilot Threat Model

Before writing a single line of crypto, enumerate what you're protecting and from whom.

**Assets:**
- Access + refresh tokens (unlock the entire account)
- Cached transaction history (financial PII)
- Account names and balances (financial PII)
- User's UPI ID / VPA

**Threat actors:**
- **Device theft** — attacker has physical access to an unlocked device
- **Malware** — another app on the device reading WealthPilot's files
- **Shoulder surfing** — someone watching the screen on the Delhi Metro
- **Binary extraction** — attacker reverse-engineers the APK/IPA to find embedded secrets

**Mitigations:**
- Tokens → SecureStore (hardware-backed Keychain/Keystore)
- Sensitive screens → biometric lock on app resume
- PII in query cache → encrypt or exclude from AsyncStorage persistence
- **Never embed client secrets** in the mobile binary — a client secret in an APK is public information
- Screen recording protection: `expo-screen-capture` to prevent screenshots on sensitive screens

**Regulatory context.** RBI's Master Direction on Digital Payment Security Controls (2021) requires strong authentication and encrypted storage for payment credentials. While WealthPilot is a read-only aggregator (not a payment initiator), if you ever add UPI send capability, PCI-DSS P2PE requirements apply to cardholder data.

## SecureStore vs AsyncStorage

This is the most important security decision in a React Native app. The two look similar in their API — both are async key-value stores — but they are fundamentally different at the OS level.

**AsyncStorage** stores data as a plain JSON file in the app's documents directory (`/data/data/com.yourapp/files/` on Android, `NSDocumentDirectory` on iOS). This directory is:
- Backed up to iCloud / Google Drive by default (tokens survive app reinstall)
- Readable by any process with root on a jailbroken/rooted device
- Visible to forensic tools used in device theft scenarios

**expo-secure-store** uses:
- **iOS**: Keychain Services. On devices with Secure Enclave (iPhone 5s+), private keys are hardware-bound. The access control flag `ACCESSIBLE_WHEN_UNLOCKED` means data is inaccessible while the device is locked — even to root processes.
- **Android**: Keystore System (API 23+). On devices with StrongBox (Pixel 3+), keys are stored in a dedicated secure chip. Without StrongBox, TEE (Trusted Execution Environment) is used. Data is encrypted with a hardware-backed key.

The rule: **if it unlocks something, it goes in SecureStore**. Tokens, PINs, encryption keys — SecureStore. UI preferences, non-sensitive query cache — AsyncStorage is fine.

```typescript
// services/TokenStore.ts
// Tokens MUST live in SecureStore, not AsyncStorage.
// AsyncStorage is a plain file. SecureStore is iOS Keychain / Android Keystore.
// On iPhone with Secure Enclave, Keychain data is hardware-bound: no process
// can read it while the device is locked, even with root.
import * as SecureStore from 'expo-secure-store';

const ACCESS_TOKEN_KEY = 'wp_access_token';
const REFRESH_TOKEN_KEY = 'wp_refresh_token';

// In-memory access token avoids SecureStore I/O on every API call.
// SecureStore on Android can be ~10ms per read; for a UI that fires
// 5 parallel queries on mount, that's 50ms of unnecessary latency.
let inMemoryAccessToken: string | null = null;

const SECURE_STORE_OPTIONS: SecureStore.SecureStoreOptions = {
  // ACCESSIBLE_WHEN_UNLOCKED: cannot be read while device is locked.
  // This is the correct choice for auth tokens.
  keychainAccessible: SecureStore.WHEN_UNLOCKED,
  // requireAuthentication: false here — biometric is enforced at app launch,
  // not per-read. Requiring auth per SecureStore read adds ~300ms per API call.
  requireAuthentication: false,
};

export async function saveTokens(accessToken: string, refreshToken: string): Promise<void> {
  inMemoryAccessToken = accessToken;

  await Promise.all([
    SecureStore.setItemAsync(ACCESS_TOKEN_KEY, accessToken, SECURE_STORE_OPTIONS),
    SecureStore.setItemAsync(REFRESH_TOKEN_KEY, refreshToken, SECURE_STORE_OPTIONS),
  ]);
}

export function getAccessToken(): string | null {
  return inMemoryAccessToken;
}

export async function getRefreshToken(): Promise<string | null> {
  return SecureStore.getItemAsync(REFRESH_TOKEN_KEY, SECURE_STORE_OPTIONS);
}

export async function hydrateAccessToken(): Promise<string | null> {
  const token = await SecureStore.getItemAsync(ACCESS_TOKEN_KEY, SECURE_STORE_OPTIONS);
  inMemoryAccessToken = token;
  return token;
}

export async function clearTokens(): Promise<void> {
  inMemoryAccessToken = null;

  await Promise.all([
    SecureStore.deleteItemAsync(ACCESS_TOKEN_KEY, SECURE_STORE_OPTIONS),
    SecureStore.deleteItemAsync(REFRESH_TOKEN_KEY, SECURE_STORE_OPTIONS),
  ]);
}

export async function hasTokens(): Promise<boolean> {
  const token = await SecureStore.getItemAsync(REFRESH_TOKEN_KEY, SECURE_STORE_OPTIONS);
  return token !== null;
}
```

Call `hydrateAccessToken()` at app startup (before any API calls) to warm the in-memory cache. After that, all API request interceptors call the synchronous `getAccessToken()`.

## Biometrics with expo-local-authentication

WealthPilot uses biometrics in two places:
1. **App lock screen** — required when the app comes to foreground from background
2. **Confirm transfer screen** — required before initiating any outbound payment

The `expo-local-authentication` API in SDK 52:

- `hasHardwareAsync()` — does the device have a biometric sensor at all? (False on old budget Android)
- `isEnrolledAsync()` — has the user set up biometrics? (False if they skipped fingerprint enrollment)
- `authenticateAsync(options)` — trigger the system prompt
- `supportedAuthenticationTypesAsync()` — returns `AuthenticationType[]` (FINGERPRINT, FACIAL_RECOGNITION, IRIS)

```typescript
// hooks/useBiometricAuth.ts
import { useState, useEffect, useCallback } from 'react';
import * as LocalAuthentication from 'expo-local-authentication';

type BiometricAuthState = {
  isAuthenticated: boolean;
  isAvailable: boolean;
  isChecking: boolean;
  authType: LocalAuthentication.AuthenticationType[];
  authenticate: (reason?: string) => Promise<boolean>;
  reset: () => void;
};

export function useBiometricAuth(): BiometricAuthState {
  const [isAuthenticated, setIsAuthenticated] = useState(false);
  const [isAvailable, setIsAvailable] = useState(false);
  const [isChecking, setIsChecking] = useState(true);
  const [authType, setAuthType] = useState<LocalAuthentication.AuthenticationType[]>([]);

  useEffect(() => {
    async function checkHardware() {
      const hasHardware = await LocalAuthentication.hasHardwareAsync();
      const isEnrolled = await LocalAuthentication.isEnrolledAsync();
      const supported = await LocalAuthentication.supportedAuthenticationTypesAsync();

      setIsAvailable(hasHardware && isEnrolled);
      setAuthType(supported);
      setIsChecking(false);
    }

    checkHardware();
  }, []);

  const authenticate = useCallback(async (reason?: string): Promise<boolean> => {
    if (!isAvailable) {
      // If biometrics aren't available, fall back to device PIN/passcode.
      // This is a security downgrade but better than blocking the user entirely.
      const result = await LocalAuthentication.authenticateAsync({
        promptMessage: reason ?? 'Confirm your identity',
        disableDeviceFallback: false,
        cancelLabel: 'Cancel',
      });
      const success = result.success;
      setIsAuthenticated(success);
      return success;
    }

    const hasTypes = authType.includes(LocalAuthentication.AuthenticationType.FACIAL_RECOGNITION)
      ? 'Face ID'
      : 'fingerprint';

    const result = await LocalAuthentication.authenticateAsync({
      promptMessage: reason ?? `Use ${hasTypes} to unlock WealthPilot`,
      disableDeviceFallback: false,
      fallbackLabel: 'Use PIN',
      cancelLabel: 'Cancel',
    });

    if (result.success) {
      setIsAuthenticated(true);
      return true;
    }

    if (result.error === 'user_cancel') {
      return false;
    }

    if (result.error === 'lockout' || result.error === 'lockout_permanent') {
      // Too many failed attempts. The OS has locked biometrics.
      // Show a message and require device PIN.
      return false;
    }

    return false;
  }, [isAvailable, authType]);

  const reset = useCallback(() => {
    setIsAuthenticated(false);
  }, []);

  return { isAuthenticated, isAvailable, isChecking, authType, authenticate, reset };
}
```

Usage in the app lock screen:

```tsx
// app/lock.tsx
import { useEffect } from 'react';
import { View, Text, StyleSheet, Pressable } from 'react-native';
import { router } from 'expo-router';
import { useBiometricAuth } from '@/hooks/useBiometricAuth';

export default function LockScreen() {
  const { isAuthenticated, isChecking, authenticate } = useBiometricAuth();

  useEffect(() => {
    if (!isChecking) {
      authenticate('Unlock WealthPilot');
    }
  }, [isChecking, authenticate]);

  useEffect(() => {
    if (isAuthenticated) {
      router.replace('/(tabs)/dashboard');
    }
  }, [isAuthenticated]);

  return (
    <View style={styles.container}>
      <Text style={styles.title}>WealthPilot</Text>
      <Pressable onPress={() => authenticate('Unlock WealthPilot')} style={styles.button}>
        <Text style={styles.buttonText}>Unlock</Text>
      </Pressable>
    </View>
  );
}

const styles = StyleSheet.create({
  container: { flex: 1, justifyContent: 'center', alignItems: 'center', backgroundColor: '#0F172A' },
  title: { fontSize: 32, fontWeight: '700', color: '#F8FAFC', marginBottom: 48 },
  button: { backgroundColor: '#3B82F6', paddingHorizontal: 32, paddingVertical: 16, borderRadius: 12 },
  buttonText: { color: '#fff', fontSize: 16, fontWeight: '600' },
});
```

## Permissions Model

React Native 0.76 / Expo SDK 52 uses module-level permission APIs. The deprecated `expo-permissions` package is gone.

| Capability | Permission API |
|---|---|
| Camera | `Camera.requestCameraPermissionsAsync()` from `expo-camera` |
| Photo library | `MediaLibrary.requestPermissionsAsync()` from `expo-media-library` |
| Documents | No permission needed — `expo-document-picker` uses system picker |
| Notifications | `Notifications.requestPermissionsAsync()` from `expo-notifications` |
| Contacts | `Contacts.requestPermissionsAsync()` from `expo-contacts` |

**iOS requirements.** Every permission requires a usage string in `Info.plist`. Without it, the app crashes on the permission request. In managed Expo workflow, set these in `app.json`:

```json
{
  "expo": {
    "ios": {
      "infoPlist": {
        "NSCameraUsageDescription": "WealthPilot needs camera access to scan QR codes for UPI payments.",
        "NSPhotoLibraryUsageDescription": "WealthPilot reads bank statement PDFs from your photo library.",
        "NSFaceIDUsageDescription": "WealthPilot uses Face ID to protect your financial data."
      }
    }
  }
}
```

**Android requirements.** Permissions are declared in `AndroidManifest.xml`. In managed workflow, Expo handles this for SDK-bundled libraries. For custom permissions, use a config plugin.

The user experience rule: **request permissions at the moment of need**, not at app launch. Requesting camera permission when the user taps "Scan QR" gives context. Requesting it on first launch feels invasive and gets denied more often.

```typescript
// hooks/useDocumentImport.ts — for importing bank statements
import { useState } from 'react';
import * as DocumentPicker from 'expo-document-picker';
import * as FileSystem from 'expo-file-system';

type ImportedDocument = {
  uri: string;
  name: string;
  mimeType: string;
  size: number;
};

export function useDocumentImport() {
  const [isLoading, setIsLoading] = useState(false);

  async function pickBankStatement(): Promise<ImportedDocument | null> {
    setIsLoading(true);

    try {
      const result = await DocumentPicker.getDocumentAsync({
        type: ['application/pdf', 'text/csv'],
        copyToCacheDirectory: true,
        multiple: false,
      });

      if (result.canceled || result.assets.length === 0) {
        return null;
      }

      const asset = result.assets[0];
      const destPath = `${FileSystem.documentDirectory}statements/${asset.name}`;

      const dirInfo = await FileSystem.getInfoAsync(
        `${FileSystem.documentDirectory}statements/`
      );
      if (!dirInfo.exists) {
        await FileSystem.makeDirectoryAsync(
          `${FileSystem.documentDirectory}statements/`,
          { intermediates: true }
        );
      }

      await FileSystem.copyAsync({ from: asset.uri, to: destPath });

      return {
        uri: destPath,
        name: asset.name,
        mimeType: asset.mimeType ?? 'application/octet-stream',
        size: asset.size ?? 0,
      };
    } finally {
      setIsLoading(false);
    }
  }

  return { pickBankStatement, isLoading };
}
```

## Config Plugins

A config plugin is a function that runs at `expo prebuild` time to modify the generated iOS (`ios/`) and Android (`android/`) native projects. They exist because Expo's managed workflow generates native projects from `app.json`, and some native modifications can't be expressed in JSON.

A minimal config plugin:

```typescript
// plugins/withScreenCapturePrevention.ts
import { ConfigPlugin, withAndroidManifest, withInfoPlist } from 'expo/config-plugins';

const withScreenCapturePrevention: ConfigPlugin = (config) => {
  config = withInfoPlist(config, (iosConfig) => {
    iosConfig.modResults['UIApplicationSupportsMultipleScenes'] = false;
    return iosConfig;
  });

  config = withAndroidManifest(config, (androidConfig) => {
    const activity = androidConfig.modResults.manifest.application?.[0].activity;
    if (activity?.[0].$) {
      activity[0].$['android:windowSoftInputMode'] = 'adjustResize';
    }
    return androidConfig;
  });

  return config;
};

export default withScreenCapturePrevention;
```

Register it in `app.json`:
```json
{
  "expo": {
    "plugins": ["./plugins/withScreenCapturePrevention"]
  }
}
```

For WealthPilot, the community plugin `expo-screen-capture` handles screenshot prevention (FLAG_SECURE on Android, `UIScreen.isCaptured` observation on iOS). Use community plugins before writing custom ones — they handle edge cases across OS versions.

## File Handling

WealthPilot needs file handling for two flows:
1. Import bank statement PDF/CSV
2. Export transaction report PDF

```typescript
// services/statementParser.ts — after picking file, parse CSV
import * as FileSystem from 'expo-file-system';

type ParsedTransaction = {
  date: Date;
  description: string;
  amountPaise: number;
  type: 'credit' | 'debit';
};

export async function parseHdfcCsvStatement(fileUri: string): Promise<ParsedTransaction[]> {
  const content = await FileSystem.readAsStringAsync(fileUri, {
    encoding: FileSystem.EncodingType.UTF8,
  });

  const lines = content.split('\n').filter((line) => line.trim().length > 0);
  const dataLines = lines.slice(1);

  const transactions: ParsedTransaction[] = [];

  for (const line of dataLines) {
    const cols = line.split(',').map((c) => c.trim().replace(/"/g, ''));
    if (cols.length < 5) continue;

    const [dateStr, description, , debitStr, creditStr] = cols;

    const [day, month, year] = dateStr.split('/').map(Number);
    const date = new Date(year, month - 1, day);

    const debitRupees = parseFloat(debitStr) || 0;
    const creditRupees = parseFloat(creditStr) || 0;

    if (debitRupees > 0) {
      transactions.push({
        date,
        description,
        amountPaise: Math.round(debitRupees * 100),
        type: 'debit',
      });
    } else if (creditRupees > 0) {
      transactions.push({
        date,
        description,
        amountPaise: Math.round(creditRupees * 100),
        type: 'credit',
      });
    }
  }

  return transactions;
}
```

`FileSystem.documentDirectory` persists across app restarts. `FileSystem.cacheDirectory` can be cleared by the OS under low storage. Use `documentDirectory` for user data (imported statements), `cacheDirectory` for derived/regeneratable data.

## Debugging

**SecureStore returning null unexpectedly.** On iOS Simulator, the Keychain is shared between all simulators of the same device type. If you reset the simulator, Keychain data is preserved. Use `expo-secure-store`'s `deleteItemAsync` to explicitly clear during development. Never rely on simulator state.

**Biometric not triggering in Simulator.** Use Simulator → Features → Face ID/Touch ID → Enroll, then Features → Face ID → Matching Face/Non-matching Face. `hasHardwareAsync()` returns false on simulators without enrollment. For CI: mock `expo-local-authentication` with `jest.mock('expo-local-authentication', ...)`.

**Permission denied even after `requestPermissionsAsync`.** On iOS, once a user denies a permission, the system won't show the prompt again. `requestPermissionsAsync` returns `{ status: 'denied' }` without showing UI. You must deep-link to Settings: `Linking.openSettings()`. Always check for `'denied'` vs `'undetermined'` and handle both cases.

**Config plugin not applying.** Config plugins only run during `expo prebuild`. If you're using Expo Go, plugins are ignored — Expo Go ships with a fixed native binary. For plugin testing you must use a development build (`eas build --profile development`) or `npx expo run:ios`.

**expo-document-picker on Android crashes.** Document picker requires the `READ_EXTERNAL_STORAGE` permission on Android < 13. On Android 13+, use `READ_MEDIA_DOCUMENTS`. The `expo-document-picker` library handles this automatically for SDK 52 targets.

**SecureStore size limit.** iOS Keychain has a 2KB limit per item. Don't try to store a JWT access token + refresh token + user profile in a single SecureStore entry. Store tokens individually; profile data goes in AsyncStorage.

## Checkpoint

1. Explain the hardware security difference between `AsyncStorage` and `expo-secure-store` on an iPhone with Secure Enclave. What happens when the device is locked?

2. The `TokenStore` module keeps an in-memory copy of the access token. What risk does this introduce, and what event would cause the in-memory token to become invalid?

3. `useBiometricAuth` calls `LocalAuthentication.authenticateAsync` with `disableDeviceFallback: false`. When would you set this to `true`, and what's the security trade-off?

4. A user denies camera permission on first request. On next tap of "Scan QR", `requestPermissionsAsync` returns `{ status: 'denied' }` without showing a prompt. How should WealthPilot handle this?

5. What is a config plugin and when is it executed? Why do config plugins have no effect in Expo Go?

6. The `parseHdfcCsvStatement` function converts rupee strings to paise using `Math.round(rupees * 100)`. Why is `Math.round` necessary rather than simple multiplication?

7. `FileSystem.cacheDirectory` can be cleared by the OS. What WealthPilot data would be appropriate to store there vs `FileSystem.documentDirectory`?

8. An attacker reverse-engineers the WealthPilot APK. The app uses PKCE OAuth with no client secret embedded. What can the attacker do with this information, and why is it not a critical vulnerability?
