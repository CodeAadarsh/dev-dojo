# Performance and Shipping

A WealthPilot user might have 3 years of transactions — 10,000+ rows. If your transaction list takes 2 seconds to render or jank on scroll, the app feels broken regardless of how correct the underlying data is. This module covers virtualization, re-render auditing, Hermes profiling, and the full EAS build/submit/OTA pipeline.

## FlatList vs FlashList

React Native's `FlatList` is built on `ScrollView` with windowing. It renders a window of items and recycles off-screen cells. It works for small-to-medium lists (< 500 items). Above that, it shows measurable jank.

**Why FlatList struggles at scale:**

- It measures every item's height when it first renders, then again when items change — O(n) measure calls
- Its recycling algorithm is conservative — it keeps more items mounted than necessary
- JavaScript bridge overhead: each visible item triggers measure/layout communication

**FlashList** (Shopify, `@shopify/flash-list`) uses `RecyclerListView` under the hood:

- Recycles the actual native view instances — dramatically fewer allocations
- `estimatedItemSize` lets it skip measurement for most items (critical — if wrong by >20%, you get scroll position drift)
- Renders ~5x faster at 10k items in Shopify's benchmarks
- Drop-in replacement for FlatList: same `data`, `renderItem`, `keyExtractor` props

For WealthPilot's transaction history: **FlashList is the right choice**. The list is infinite-scrollable, items are uniform height (transaction cards), and the `estimatedItemSize` is easy to know (72px).

```tsx
// components/TransactionList.tsx
import React, { useCallback } from 'react';
import { View, Text, StyleSheet, Pressable } from 'react-native';
import { FlashList, ListRenderItem } from '@shopify/flash-list';
import { router } from 'expo-router';
import { useQuery } from '@tanstack/react-query';
import { db } from '@/db/client';
import { transactions } from '@/db/schema';
import { desc } from 'drizzle-orm';

type Transaction = {
  id: string;
  description: string;
  amountPaise: number;
  categoryId: string | null;
  transactedAt: Date;
  type: 'credit' | 'debit';
};

type AccountSummary = {
  totalBalancePaise: number;
  accountName: string;
};

function formatPaise(paise: number): string {
  const rupees = Math.abs(paise) / 100;
  return new Intl.NumberFormat('en-IN', {
    style: 'currency',
    currency: 'INR',
    minimumFractionDigits: rupees % 1 === 0 ? 0 : 2,
    maximumFractionDigits: 2,
  }).format(rupees);
}

type TransactionItemProps = {
  item: Transaction;
  onPress: (id: string) => void;
};

const TransactionItem = React.memo(function TransactionItem({
  item,
  onPress,
}: TransactionItemProps) {
  const isDebit = item.type === 'debit';

  return (
    <Pressable
      onPress={() => onPress(item.id)}
      style={styles.item}
      android_ripple={{ color: 'rgba(255,255,255,0.08)' }}
    >
      <View style={styles.itemLeft}>
        <Text style={styles.itemDescription} numberOfLines={1}>
          {item.description}
        </Text>
        <Text style={styles.itemDate}>
          {item.transactedAt.toLocaleDateString('en-IN', {
            day: 'numeric',
            month: 'short',
          })}
        </Text>
      </View>
      <Text style={[styles.itemAmount, isDebit ? styles.debit : styles.credit]}>
        {isDebit ? '−' : '+'}{formatPaise(item.amountPaise)}
      </Text>
    </Pressable>
  );
});

type BalanceSummaryProps = {
  summary: AccountSummary;
};

function BalanceSummary({ summary }: BalanceSummaryProps) {
  return (
    <View style={styles.summaryContainer}>
      <Text style={styles.summaryLabel}>{summary.accountName}</Text>
      <Text style={styles.summaryBalance}>
        {formatPaise(summary.totalBalancePaise)}
      </Text>
    </View>
  );
}

type TransactionListProps = {
  accountId: string;
  summary: AccountSummary;
};

export function TransactionList({ accountId, summary }: TransactionListProps) {
  const { data, isLoading } = useQuery({
    queryKey: ['transactions', accountId],
    queryFn: async (): Promise<Transaction[]> => {
      const rows = await db
        .select()
        .from(transactions)
        .orderBy(desc(transactions.transactedAt))
        .limit(500);

      return rows.map((row) => ({
        id: row.id,
        description: row.description,
        amountPaise: Math.abs(row.amountPaise),
        categoryId: row.categoryId,
        transactedAt: row.transactedAt,
        type: row.amountPaise < 0 ? 'debit' : 'credit',
      }));
    },
    networkMode: 'offlineFirst',
    staleTime: 1000 * 30,
  });

  const handlePress = useCallback((id: string) => {
    router.push(`/(tabs)/transactions/${id}`);
  }, []);

  const renderItem = useCallback<ListRenderItem<Transaction>>(
    ({ item }) => <TransactionItem item={item} onPress={handlePress} />,
    [handlePress]
  );

  const keyExtractor = useCallback((item: Transaction) => item.id, []);

  if (isLoading) {
    return (
      <View style={styles.loadingContainer}>
        <Text style={styles.loadingText}>Loading transactions…</Text>
      </View>
    );
  }

  return (
    <FlashList
      data={data ?? []}
      renderItem={renderItem}
      keyExtractor={keyExtractor}
      estimatedItemSize={72}
      ListHeaderComponent={<BalanceSummary summary={summary} />}
      contentContainerStyle={styles.listContent}
      showsVerticalScrollIndicator={false}
    />
  );
}

const styles = StyleSheet.create({
  item: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    alignItems: 'center',
    paddingHorizontal: 16,
    paddingVertical: 14,
    backgroundColor: '#1E293B',
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: '#334155',
    height: 72,
  },
  itemLeft: { flex: 1, marginRight: 12 },
  itemDescription: { fontSize: 15, color: '#F1F5F9', fontWeight: '500' },
  itemDate: { fontSize: 12, color: '#94A3B8', marginTop: 4 },
  itemAmount: { fontSize: 15, fontWeight: '600' },
  debit: { color: '#F87171' },
  credit: { color: '#4ADE80' },
  summaryContainer: {
    padding: 24,
    backgroundColor: '#0F172A',
  },
  summaryLabel: { fontSize: 13, color: '#94A3B8', textTransform: 'uppercase', letterSpacing: 1 },
  summaryBalance: { fontSize: 36, fontWeight: '700', color: '#F8FAFC', marginTop: 8 },
  listContent: { paddingBottom: 100 },
  loadingContainer: { flex: 1, justifyContent: 'center', alignItems: 'center' },
  loadingText: { color: '#94A3B8', fontSize: 15 },
});
```

Key points in this component:
- `renderItem` is wrapped in `useCallback` with stable `handlePress` dependency — no new function reference on every render
- `TransactionItem` is wrapped in `React.memo` — skips re-render if props are identical
- `height: 72` in `styles.item` matches `estimatedItemSize={72}` exactly — zero scroll drift
- `StyleSheet.create` hoists style objects out of the render path — no new object allocation per render

## The Re-render Audit

React Native re-renders are expensive because they drive the native layout engine. Every unnecessary re-render is wasted JS thread time.

**The two most common self-inflicted re-render bombs:**

1. `renderItem={() => <TransactionItem />}` — arrow function in JSX creates a new function reference every time the parent renders. `FlatList`/`FlashList` sees a new `renderItem` prop → re-renders every visible item. Fix: `useCallback`.

2. `style={{ padding: 16, margin: 8 }}` — object literal in JSX creates a new object every render. The component receives a new `style` prop → re-renders. Fix: `StyleSheet.create` moves the object to module scope.

**Detecting unnecessary re-renders.** React DevTools Profiler (in Flipper or standalone) highlights which components re-rendered and why. `why-did-you-render` library wraps components and logs the reason each re-render occurs.

**`useMemo` for derived data.** If you compute "total debit this month" from the transactions array in a component, wrap it in `useMemo`:

```typescript
const monthlyDebitPaise = useMemo(() => {
  const now = new Date();
  return (data ?? [])
    .filter((tx) => {
      const d = tx.transactedAt;
      return tx.type === 'debit' &&
        d.getMonth() === now.getMonth() &&
        d.getFullYear() === now.getFullYear();
    })
    .reduce((sum, tx) => sum + tx.amountPaise, 0);
}, [data]);
```

Without `useMemo`, this runs on every parent render even if `data` hasn't changed.

## Hermes Profiling

Hermes is the JavaScript engine for React Native 0.76+ (it's the only engine — JSC was removed). It compiles JS to bytecode at build time, reducing startup time by ~40% vs JSC.

**Profiling workflow:**

1. Connect a physical device to Xcode (iOS) or Android Studio (Android)
2. Open React Native DevTools: in Metro, press `j` to open the debugger
3. Navigate to the **Profiler** tab
4. Press Record, perform the action you want to profile (e.g., scroll through 1000 transactions), stop recording
5. Inspect the flame chart

**Reading the flame chart:**

- **JS Thread** — your JavaScript, React reconciliation, event handlers
- **UI Thread** — native layout and rendering
- **Background Thread** — network, SQLite, timers

A healthy scroll should show:
- Short JS thread bursts when new items enter the viewport (< 2ms per item)
- Smooth UI thread with no long frames

A bad scroll shows long JS thread spikes (> 16ms = janky frame). Common causes: expensive `renderItem`, missing `React.memo`, or computing derived state in render.

**For WealthPilot specifically:** Profile the initial load of 500 transactions. If the SQLite query takes > 50ms, add an index. If the React render takes > 100ms, check for inline styles and missing memoization.

## EAS Build

EAS Build is Expo's managed cloud build service. It runs `expo prebuild` to generate native projects, then compiles them with Xcode / Gradle.

```json
{
  "build": {
    "development": {
      "developmentClient": true,
      "distribution": "internal",
      "ios": {
        "simulator": false
      },
      "android": {
        "buildType": "apk"
      },
      "env": {
        "APP_ENV": "development"
      }
    },
    "preview": {
      "distribution": "internal",
      "ios": {
        "simulator": false
      },
      "android": {
        "buildType": "apk"
      },
      "env": {
        "APP_ENV": "staging",
        "API_BASE_URL": "https://staging.api.wealthpilot.in"
      }
    },
    "production": {
      "ios": {
        "buildConfiguration": "Release"
      },
      "android": {
        "buildType": "app-bundle"
      },
      "env": {
        "APP_ENV": "production",
        "API_BASE_URL": "https://api.wealthpilot.in"
      }
    }
  },
  "submit": {
    "production": {
      "ios": {
        "appleId": "aadarsh24lv@gmail.com",
        "ascAppId": "1234567890",
        "appleTeamId": "ABCDEFGHIJ"
      },
      "android": {
        "serviceAccountKeyPath": "./play-store-key.json",
        "track": "internal"
      }
    }
  }
}
```

**Build profiles:**

- `development` — includes dev client, enables Metro fast refresh, internal distribution
- `preview` — TestFlight/internal track, staging API, closest to production behavior
- `production` — App Store / Play Store, Release configuration, Hermes AOT compilation

**Managed vs local credentials.** `eas build --profile production` with managed credentials: EAS stores your signing certificates and provisioning profiles. This is fine for indie projects. For enterprise: use local credentials to keep secrets out of Expo's servers.

**Billing.** Free tier: 30 iOS build minutes/month, 15 Android. Production iOS builds take ~15 minutes. Plan builds around your monthly budget.

## EAS Submit

After building, submit the artifact to the stores.

```bash
eas submit --platform ios --profile production --latest
eas submit --platform android --profile production --latest
```

`--latest` picks up the most recent build for that profile automatically.

**iOS submission requires:**
- App Store Connect app record created
- Automatic signing or downloaded `.ipa` with correct provisioning
- `ascAppId` from App Store Connect → App Information → Apple ID

**Android submission requires:**
- Google Play Console app created
- Service account with `Release Manager` role
- `serviceAccountKeyPath` pointing to the downloaded JSON key
- First upload must be manual (Play API can't create a new app listing)

**`store.config.json`** (alternative to `eas.json` submit config) for per-language store listing metadata:

```json
{
  "apple": {
    "categories": ["FINANCE"],
    "releaseNotes": {
      "en-US": "Bug fixes and performance improvements."
    }
  },
  "google": {
    "track": "internal",
    "releaseStatus": "completed",
    "releaseName": "1.2.0 (45)"
  }
}
```

## OTA Updates with expo-updates

OTA (Over The Air) updates push new JavaScript bundles to users without an App Store review. This is the most powerful tool in the Expo arsenal for financial apps that need rapid bug fixes.

**What CAN go in an OTA update:**
- JavaScript code changes
- Asset changes (images, fonts) already bundled as assets
- Bug fixes that don't touch native code

**What CANNOT go in an OTA update:**
- New native modules (require a new native build)
- Changes to `app.json` that affect native config
- New permissions
- SDK version upgrades

**`runtimeVersion` policy options:**

| Policy | Meaning | Use when |
|---|---|---|
| `"sdkVersion"` | OTA compatible with same SDK version | Most projects |
| `"nativeVersion"` | OTA compatible with same native build version | When you ship native changes independently |
| `"appVersion"` | OTA compatible with same app store version | When you sync versions strictly |
| custom string | Your own versioning scheme | Monorepos, complex native matrix |

```typescript
// app.config.ts — production-ready WealthPilot configuration
import { ExpoConfig, ConfigContext } from 'expo/config';

const IS_PROD = process.env.APP_ENV === 'production';
const IS_STAGING = process.env.APP_ENV === 'staging';

export default ({ config }: ConfigContext): ExpoConfig => ({
  ...config,
  name: IS_PROD ? 'WealthPilot' : IS_STAGING ? 'WealthPilot Staging' : 'WealthPilot Dev',
  slug: 'wealthpilot',
  version: '1.2.0',
  orientation: 'portrait',
  icon: './assets/icon.png',
  userInterfaceStyle: 'dark',
  splash: {
    image: './assets/splash.png',
    resizeMode: 'contain',
    backgroundColor: '#0F172A',
  },
  scheme: 'wealthpilot',
  ios: {
    supportsTablet: false,
    bundleIdentifier: IS_PROD
      ? 'in.wealthpilot.app'
      : IS_STAGING
      ? 'in.wealthpilot.app.staging'
      : 'in.wealthpilot.app.dev',
    infoPlist: {
      NSFaceIDUsageDescription: 'WealthPilot uses Face ID to protect your financial data.',
      NSCameraUsageDescription: 'WealthPilot uses the camera to scan QR codes.',
      ITSAppUsesNonExemptEncryption: false,
    },
    associatedDomains: ['applinks:wealthpilot.in'],
  },
  android: {
    package: IS_PROD
      ? 'in.wealthpilot.app'
      : IS_STAGING
      ? 'in.wealthpilot.app.staging'
      : 'in.wealthpilot.app.dev',
    versionCode: 45,
    adaptiveIcon: {
      foregroundImage: './assets/adaptive-icon.png',
      backgroundColor: '#0F172A',
    },
    permissions: ['RECEIVE_BOOT_COMPLETED', 'VIBRATE'],
    intentFilters: [
      {
        action: 'VIEW',
        autoVerify: true,
        data: [{ scheme: 'https', host: 'wealthpilot.in', pathPrefix: '/app' }],
        category: ['BROWSABLE', 'DEFAULT'],
      },
    ],
  },
  plugins: [
    'expo-router',
    'expo-secure-store',
    [
      'expo-local-authentication',
      { faceIDPermission: 'WealthPilot uses Face ID to protect your financial data.' },
    ],
    ['expo-notifications', { icon: './assets/notification-icon.png', color: '#3B82F6' }],
    ['@shopify/flash-list', {}],
  ],
  updates: {
    enabled: true,
    checkAutomatically: 'ON_LOAD',
    fallbackToCacheTimeout: 3000,
    requestHeaders: {
      'expo-channel-name': IS_PROD ? 'production' : IS_STAGING ? 'staging' : 'development',
    },
  },
  runtimeVersion: {
    policy: 'sdkVersion',
  },
  extra: {
    eas: {
      projectId: 'xxxxxxxx-xxxx-xxxx-xxxx-xxxxxxxxxxxx',
    },
    apiBaseUrl: process.env.API_BASE_URL ?? 'https://api.wealthpilot.in',
  },
});
```

**Manual update check for critical patches.** Don't wait for `ON_LOAD`; let users pull the update immediately:

```typescript
// hooks/useOTAUpdate.ts
import { useEffect, useState } from 'react';
import * as Updates from 'expo-updates';

export function useOTAUpdate() {
  const [isUpdateAvailable, setIsUpdateAvailable] = useState(false);
  const [isDownloading, setIsDownloading] = useState(false);

  useEffect(() => {
    if (!Updates.isEmbeddedLaunch) return;

    Updates.checkForUpdateAsync()
      .then(({ isAvailable }) => setIsUpdateAvailable(isAvailable))
      .catch(() => {});
  }, []);

  async function downloadAndReload() {
    setIsDownloading(true);
    try {
      await Updates.fetchUpdateAsync();
      await Updates.reloadAsync();
    } finally {
      setIsDownloading(false);
    }
  }

  return { isUpdateAvailable, isDownloading, downloadAndReload };
}
```

**Channel-based rollout.** `expo-updates` channels map to EAS Update channels. Push to `staging` first, verify, then `eas update --channel production`. This is your canary deployment system.

**The safety rule.** Never put a breaking database schema migration in an OTA update. If the new JS expects a column that doesn't exist in the SQLite schema, the app crashes for all users on the previous native build that download the OTA. Schema migrations must be paired with native builds (new app store version).

## Debugging

**FlashList blank items or wrong scroll position.** `estimatedItemSize` is wrong. Measure your actual item height with `onLayout` and hard-code the result. If items are variable height, use `overrideItemLayout` to provide the actual height per index.

**Re-renders not stopping despite `React.memo`.** `React.memo` does a shallow comparison. If a prop is an object or array literal created inline (`onPress={() => fn(item.id)}`), it's a new reference every render. The fix is `useCallback`. Confirm with the React DevTools Profiler — hover over the orange re-render bar to see which prop changed.

**Hermes profiler shows long UI thread frames.** This is native layout work, not JS. Causes: `flex` with dynamic heights (expensive layout calculation), `borderRadius` on many items (GPU compositing), animated shadows on Android (use `elevation` instead of `shadow*` props on Android). Check the native profiler in Xcode Instruments or Android Studio CPU Profiler.

**OTA update not reaching users.** Verify the channel name matches between `app.config.ts` (`expo-channel-name` header) and the EAS Update channel you pushed to. `eas update --channel production` with `app.config.ts` sending `development` channel header means users never see the update.

**EAS Build fails on `expo prebuild`.** Usually a config plugin is broken — the error message will name the plugin. Run `npx expo prebuild --clean` locally to reproduce the error outside EAS. The `--clean` flag deletes `ios/` and `android/` before regenerating.

**`Updates.isEmbeddedLaunch` is true.** This means the app is running the JS bundle embedded in the native build, not an OTA update. This is the initial state after a fresh install or a new native build. It's not an error.

## Checkpoint

1. `estimatedItemSize={72}` in FlashList must match the actual rendered height. What symptom appears when this value is significantly wrong?

2. Explain why `renderItem={() => <TransactionItem item={item} />}` causes every visible item to re-render on each parent render, even when `TransactionItem` is wrapped in `React.memo`.

3. `StyleSheet.create` is not required in React Native — inline style objects work. What is the specific performance benefit of using `StyleSheet.create` and when does it matter most?

4. The Hermes profiler shows a 40ms JS thread spike when scrolling. The flame chart shows time in `Intl.NumberFormat.format`. How would you fix this in `TransactionItem`?

5. What is the difference between `development`, `preview`, and `production` EAS Build profiles in terms of what gets built and where it's distributed?

6. A critical bug is found that crashes WealthPilot when viewing transactions with a description longer than 255 characters. Can this be fixed via OTA update? What determines your answer?

7. `runtimeVersion: { policy: 'sdkVersion' }` means OTA updates are compatible within the same Expo SDK version. What happens if a user is on an old binary (SDK 52) and you push an OTA update built with SDK 53?

8. The `useOTAUpdate` hook checks `Updates.isEmbeddedLaunch` before calling `checkForUpdateAsync`. Why? What does `isEmbeddedLaunch` being false indicate about the currently running bundle?
