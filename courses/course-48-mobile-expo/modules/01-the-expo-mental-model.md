# The Expo Mental Model

> **Module 01 · Course 48** — You ship Next.js apps daily: Webpack bundles JS, Node serves it, the browser renders it. Mobile flips every assumption. This module maps the React Native + Expo stack onto concepts you already own — and closes the gap where the analogy breaks.

---

## The Architecture Shift

React Native 0.75 and earlier used a **bridge**: a serialized JSON message queue shuttled data between the JS thread and the native UI thread. Every `setState`, every gesture callback, every layout measurement crossed that queue as a string. The bridge was asynchronous by design — if the JS thread was busy, your animation stuttered.

React Native 0.76 ships the **New Architecture** on by default. The bridge is gone.

```
OLD ARCHITECTURE (≤ 0.75)
──────────────────────────
JS Thread                     Native Thread
─────────                     ─────────────
{ type: 'CREATE_VIEW',        (deserialize JSON)
  props: { ... }   }  ───►    UIManager.createView(...)
  (serialized JSON)
  
Async. Every call crosses. Shadow thread does layout separately.
Profiler shows "bridge overhead" in Systrace.

NEW ARCHITECTURE (0.76+)
──────────────────────────
JS Thread (Hermes)            Native Thread
──────────────────            ─────────────
JSI Host Object ◄────────────► C++ TurboModule
     │                              │
     └── synchronous, no copy       └── registered via codegen
     
Fabric renderer owns its own C++ shadow tree.
State update ──► diffing in C++ ──► commit to UI on native thread.
No serialization. No async hop for layout reads.
```

**JSI (JavaScript Interface)** is the key primitive. It lets JS hold a direct reference to a C++ object. When you call `nativeModule.getConstants()` through JSI, you are calling a C++ function synchronously from the JS thread — no queue, no serialization.

**TurboModules** are native modules written against the JSI contract. They are loaded lazily (on first call, not at app start), which cuts startup time.

**Fabric** is the new renderer. It manages a C++ shadow tree that mirrors your React element tree. Layout is computed in C++ (Yoga), committed atomically to the native view hierarchy. Because the shadow tree lives in C++ (not JS), Reanimated 3 can drive animations entirely on the native thread without touching JS at all.

**Bridgeless mode** (default in RN 0.76) removes the legacy bridge binary entirely. If you have a native module that still uses the old bridge API, it breaks in bridgeless mode. When you see `NativeModules.XXX is undefined`, that module has not been migrated yet.

---

## Managed Workflow and Prebuild

Expo's managed workflow is the equivalent of a Next.js monorepo with a managed Vercel deployment: you write JS/TS, declare your config, and the platform handles the native build artifacts.

The key insight: **you never commit `ios/` or `android/`**. Those directories are build artifacts, generated on demand.

```bash
npx expo prebuild          # generate ios/ and android/ from your config
npx expo prebuild --clean  # nuke and regenerate (safe to run any time)
```

`prebuild` reads `app.config.ts` and runs your **config plugins** — TypeScript functions that modify the generated Xcode project and Gradle files programmatically. This is Expo's answer to ejecting: you can reach into native code without permanently owning the native files.

The plugin contract is:
```
(config: ExpoConfig) => ExpoConfig
```

A plugin receives the config, mutates or augments it, and returns it. The `withAndroidManifest`, `withInfoPlist`, `withAppBuildGradle` helpers let you patch specific native files. Under the hood, `prebuild` applies your plugins in order and writes the result into `ios/` and `android/`.

`.gitignore` for Expo managed workflow:
```
ios/
android/
.expo/
```

---

## Hermes: Ahead-of-Time Bytecode

The JS engine in React Native is **Hermes**, not V8. Hermes is designed for cold-start performance on constrained devices. The critical difference from V8 or JavaScriptCore:

**Hermes compiles to bytecode at build time, not at runtime.**

When you run `eas build`, Hermes compiles your JS bundle into `.hbc` (Hermes bytecode) format. The device receives a binary that the runtime can execute directly — no parse phase, no JIT warmup at launch.

Measured impact on a mid-range Android device:
```
                  JavaScriptCore    Hermes (interpreted)    Hermes (bytecode)
TTI (cold start)      ~2.1s              ~1.6s                   ~0.8s
Peak memory           ~85MB              ~60MB                   ~45MB
Bundle parse time     ~400ms             ~180ms                  ~8ms
```

The `.hbc` file is device-architecture-independent (Hermes has its own bytecode format, not machine code). It is deterministic given the same JS input, so incremental builds can skip recompilation when the JS hasn't changed.

One gotcha: Hermes does not support all ECMAScript proposals at the same cadence as V8. As of Hermes 0.14 (bundled with RN 0.76), `WeakRef`, `FinalizationRegistry`, and generator functions work. If you use a polyfill library that detects V8-specific internals, it may misbehave.

---

## Metro Bundler

Metro is to Expo what Webpack is to Next.js — the module bundler. The comparison is instructive:

| Concern | Webpack (Next.js) | Metro (Expo) |
|---|---|---|
| Config file | `next.config.ts` / `webpack.config.js` | `metro.config.js` |
| HMR protocol | WebSocket, module-level | WebSocket, full-bundle diff |
| Symlinks | Needs `webpackFinal` alias | `resolver.disableHierarchicalLookup` |
| Code splitting | Dynamic `import()` natively | No dynamic import in Hermes; use `lazy` from `react-native-lazy-index` |
| Source maps | Inline or external `.map` | Inline or `--sourcemap-output` |
| Tree shaking | Yes, via webpack terser | Limited; `sideEffects: false` respected but less aggressive |

Metro uses a **resolver** that understands React Native platform extensions (`.ios.ts`, `.android.ts`). When you import `./Button`, Metro resolves `Button.ios.ts` on iOS and `Button.android.ts` on Android before falling back to `Button.ts`. This is the mobile equivalent of Next.js's conditional exports.

A minimal `metro.config.js` for Expo Router + NativeWind v4:

```js
const { getDefaultConfig } = require('expo/metro-config');
const { withNativeWind } = require('nativewind/metro');

const config = getDefaultConfig(__dirname);

config.resolver.sourceExts.push('sql');

module.exports = withNativeWind(config, { input: './global.css' });
```

**Key Metro concepts:**
- `resolver.sourceExts` — file extensions Metro will treat as JS modules (add `sql` for Drizzle migrations)
- `resolver.assetExts` — extensions treated as static assets (images, fonts)
- `watchFolders` — additional directories outside the project root to watch (useful for monorepos)
- `transformer.minifierConfig` — passed to Hermes or Terser during production builds

---

## Expo Go vs Dev Client

This is the most confusing thing for Next.js developers who are used to `npm run dev` just working.

**Expo Go** is a pre-built iOS/Android app published by Expo. It contains a fixed set of Expo SDK modules compiled at a specific version. You scan a QR code and your JS bundle runs inside Expo Go's pre-built binary.

The limitation is fundamental: if your app uses a native module that is not included in Expo Go's binary (say, `react-native-nfc-manager`, or a custom Java SDK), Expo Go cannot run it. The binary is fixed.

**Expo Dev Client** is a binary YOU build. It includes exactly the native modules your `package.json` declares. You build it once with `eas build --profile development`, install the `.ipa` or `.apk` on your device, and from that point `npx expo start` streams your JS to your custom binary.

```
Expo Go                              Expo Dev Client
────────────────────────────────     ──────────────────────────────────
Pre-built by Expo                    Built by you via EAS Build
Fixed set of native modules          Your exact package.json deps
Instant start (no build)             One-time ~15 min EAS build
Cannot use custom native code        Can use any native module
Version locked to Expo Go app        Version locked to your build
Great for learning                   Required for production-quality dev
```

For WealthPilot, you need Dev Client the moment you add `expo-local-authentication` (biometric) or any UPI-deep-link handling — both require native code not in Expo Go.

---

## Code Snippet 1 — `app.config.ts`

```typescript
import { ExpoConfig, ConfigContext } from 'expo/config';

export default ({ config }: ConfigContext): ExpoConfig => ({
  ...config,
  name: 'WealthPilot',
  slug: 'wealthpilot',
  version: '1.0.0',
  orientation: 'portrait',
  scheme: 'wealthpilot',
  userInterfaceStyle: 'automatic',
  icon: './assets/icon.png',
  splash: {
    image: './assets/splash.png',
    resizeMode: 'contain',
    backgroundColor: '#0f172a',
  },
  assetBundlePatterns: ['**/*'],
  ios: {
    supportsTablet: false,
    bundleIdentifier: 'com.codeaadarsh.wealthpilot',
    buildNumber: '1',
    infoPlist: {
      NSFaceIDUsageDescription:
        'WealthPilot uses Face ID to protect your financial data.',
      NSCameraUsageDescription:
        'WealthPilot uses the camera to scan UPI QR codes.',
    },
    associatedDomains: ['applinks:wealthpilot.app'],
    entitlements: {
      'com.apple.developer.associated-domains': ['applinks:wealthpilot.app'],
    },
  },
  android: {
    package: 'com.codeaadarsh.wealthpilot',
    versionCode: 1,
    adaptiveIcon: {
      foregroundImage: './assets/adaptive-icon.png',
      backgroundColor: '#0f172a',
    },
    permissions: [
      'android.permission.USE_BIOMETRIC',
      'android.permission.USE_FINGERPRINT',
      'android.permission.CAMERA',
    ],
    intentFilters: [
      {
        action: 'VIEW',
        autoVerify: true,
        data: [{ scheme: 'https', host: 'wealthpilot.app', pathPrefix: '/link' }],
        category: ['BROWSABLE', 'DEFAULT'],
      },
    ],
  },
  plugins: [
    'expo-router',
    [
      'expo-notifications',
      {
        icon: './assets/notification-icon.png',
        color: '#6366f1',
        sounds: [],
      },
    ],
    [
      'expo-local-authentication',
      {
        faceIDPermission:
          'Allow WealthPilot to use Face ID for secure login.',
      },
    ],
    'expo-secure-store',
    [
      'expo-build-properties',
      {
        android: {
          compileSdkVersion: 35,
          targetSdkVersion: 35,
          buildToolsVersion: '35.0.0',
          newArchEnabled: true,
        },
        ios: {
          newArchEnabled: true,
          deploymentTarget: '16.0',
        },
      },
    ],
  ],
  experiments: {
    typedRoutes: true,
  },
  extra: {
    apiBaseUrl: process.env.EXPO_PUBLIC_API_BASE_URL ?? 'https://api.wealthpilot.app',
    eas: {
      projectId: process.env.EAS_PROJECT_ID ?? '',
    },
  },
});
```

---

## Code Snippet 2 — `app/_layout.tsx`

```typescript
import { useEffect } from 'react';
import { Stack } from 'expo-router';
import { StatusBar } from 'expo-status-bar';
import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { PersistQueryClientProvider } from '@tanstack/react-query-persist-client';
import { createAsyncStoragePersister } from '@tanstack/query-async-storage-persister';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { SafeAreaProvider } from 'react-native-safe-area-context';
import { useFonts } from 'expo-font';
import * as SplashScreen from 'expo-splash-screen';
import { AppState, AppStateStatus } from 'react-native';
import '../global.css';

SplashScreen.preventAutoHideAsync();

const queryClient = new QueryClient({
  defaultOptions: {
    queries: {
      staleTime: 1000 * 60 * 5,
      gcTime: 1000 * 60 * 60 * 24,
      retry: 2,
    },
  },
});

const asyncStoragePersister = createAsyncStoragePersister({
  storage: AsyncStorage,
  key: 'WEALTHPILOT_QUERY_CACHE',
  throttleTime: 1000,
});

export default function RootLayout() {
  const [fontsLoaded] = useFonts({
    'Inter-Regular': require('../assets/fonts/Inter-Regular.ttf'),
    'Inter-Medium': require('../assets/fonts/Inter-Medium.ttf'),
    'Inter-SemiBold': require('../assets/fonts/Inter-SemiBold.ttf'),
    'Inter-Bold': require('../assets/fonts/Inter-Bold.ttf'),
  });

  useEffect(() => {
    if (fontsLoaded) {
      SplashScreen.hideAsync();
    }
  }, [fontsLoaded]);

  useEffect(() => {
    const subscription = AppState.addEventListener(
      'change',
      (state: AppStateStatus) => {
        if (state === 'active') {
          queryClient.invalidateQueries();
        }
      },
    );
    return () => subscription.remove();
  }, []);

  if (!fontsLoaded) return null;

  return (
    <GestureHandlerRootView style={{ flex: 1 }}>
      <SafeAreaProvider>
        <PersistQueryClientProvider
          client={queryClient}
          persistOptions={{ persister: asyncStoragePersister }}
        >
          <StatusBar style="auto" />
          <Stack screenOptions={{ headerShown: false }}>
            <Stack.Screen name="(auth)" />
            <Stack.Screen name="(app)" />
          </Stack>
        </PersistQueryClientProvider>
      </SafeAreaProvider>
    </GestureHandlerRootView>
  );
}
```

---

## Debugging

**Metro not picking up a new native module after `npm install`:** You added a package with native code. Metro only bundles JS — the native code needs to be compiled into the binary. Run `npx expo prebuild` and rebuild your Dev Client. Expo Go will never pick this up.

**`undefined is not an object (evaluating 'TurboModuleRegistry.getEnforcing')`:** A TurboModule is registered by its native name. This error means the native binary doesn't include the module's compiled code. Same fix: prebuild + rebuild.

**HMR shows "Loading..." forever on Android emulator:** The emulator can't reach your machine's Metro port. Run `adb reverse tcp:8081 tcp:8081` to forward the port from the emulator to your host.

**`new NativeEventEmitter()` warning:** Legacy bridge event emitters break in bridgeless mode. The module in question hasn't migrated to the new architecture. Pin the package to a version that supports RN 0.76 or fork and migrate it.

**Hermes syntax error but code runs fine in browser:** Hermes lags behind V8. Use `npx react-native-community/cli bundle` to test locally. Common culprits: RegExp `v` flag, `Array.prototype.at()` in older Hermes versions, top-level `await` outside async functions.

---

## Checkpoint

1. What is JSI, and how does it differ from the old bridge in terms of data serialization?
2. When you run `npx expo prebuild --clean`, which files are deleted and regenerated? Is it safe to run on a project where you've manually edited `ios/`?
3. Explain the lifecycle of a `.hbc` file: when is it created, by what tool, and what does the device do with it at startup?
4. A teammate adds `react-native-fingerprint-scanner` (a package with Kotlin native code) and runs `npx expo start`. They're using Expo Go. What error will they see, and what's the fix?
5. In Metro's resolver, what is the platform extension resolution order when you import `'./Button'` on iOS, and there are files `Button.tsx`, `Button.ios.tsx`, and `Button.native.tsx` present?
6. The `AppState` listener in `_layout.tsx` calls `queryClient.invalidateQueries()` when the app becomes active. What is the Next.js equivalent of this behavior, and why is it needed on mobile but not web?
7. What does `newArchEnabled: true` in `expo-build-properties` control, and what breaks if you enable it while still using an unmigrated legacy native module?
8. Explain the difference between `staleTime` and `gcTime` in the QueryClient default options shown in the layout. What happens to a query that is `stale` but not yet garbage collected?
