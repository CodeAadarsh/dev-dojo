# UI and Styling

> **Module 03 · Course 48** — On the web you have a viewport, `px`, grid, and `overflow: scroll`. On mobile you have a device with a notch, density-independent points, and a layout engine that only knows flexbox column. This module maps your CSS instincts to what React Native actually does — and fills in the gaps where the analogy breaks completely.

---

## Mobile Flexbox vs Web Flexbox

React Native's layout engine is **Yoga**, a C++ implementation of a subset of CSS flexbox. The API is intentionally close to CSS, but three defaults are flipped:

| Property | CSS default | React Native default |
|---|---|---|
| `flexDirection` | `row` | `column` |
| `alignContent` | `stretch` | `flex-start` |
| `flexShrink` | `1` | `0` |

The `column` default matters immediately: when you open a new screen and render a `View`, its children stack vertically without you writing `flexDirection: 'column'`. This is the right default for mobile screens.

**`flex: 1` is not the same as CSS `flex: 1`.**

In CSS, `flex: 1` expands to `flex-grow: 1; flex-shrink: 1; flex-basis: 0%`. In React Native, `flex: 1` means "take all remaining space in the parent's main axis." If the parent has no explicit size, `flex: 1` does nothing — the parent must have a measured size for children to flex into.

The common pattern:

```typescript
// Root GestureHandlerRootView must be flex: 1 for the entire screen to fill
<GestureHandlerRootView style={{ flex: 1 }}>
  <SafeAreaProvider>
    <Stack />  {/* Stack takes all space because parent is flex: 1 */}
  </SafeAreaProvider>
</GestureHandlerRootView>
```

**There is no `display: grid`**. React Native has no grid layout primitive. Use nested flexbox rows or `FlatList`'s `numColumns` for grid-like layouts.

**Dimensions are in dp (density-independent pixels), not px.** On a 3× density device, `width: 100` renders as 300 physical pixels. Use `Dimensions.get('window')` for screen dimensions, or `useWindowDimensions()` for the reactive hook version.

**`position: 'absolute'` works**, but there is no `z-index` property — use `zIndex` (note: camelCase, number). Stacking context is per-parent.

---

## Safe Areas

Every modern phone has a region of the screen that is obscured by hardware: the notch (iPhone X+), the Dynamic Island (iPhone 14 Pro+), the front camera cutout (Android), and the home indicator bar at the bottom (iPhone). React Native renders edge to edge by default — your content will slide under these obstructions unless you account for them.

The `react-native-safe-area-context` library exposes insets as numbers:

```
useSafeAreaInsets()
{
  top: 59,     // iPhone 15 Pro: 59pt for Dynamic Island + status bar
  bottom: 34,  // home indicator
  left: 0,
  right: 0,
}
```

Setup requires `SafeAreaProvider` at the root (already done in `_layout.tsx`). There are two consumption patterns:

**Pattern 1: `SafeAreaView` component** — wraps content and applies padding automatically. Use for full-screen containers that should never go under hardware obstructions.

**Pattern 2: `useSafeAreaInsets()` hook** — gives you raw numbers. Use when you need to add insets to only specific edges, or when you're combining insets with other padding.

```typescript
import { useSafeAreaInsets } from 'react-native-safe-area-context';
import { View, StyleSheet } from 'react-native';

export function ScreenHeader({ title }: { title: string }) {
  const insets = useSafeAreaInsets();
  return (
    <View style={[styles.header, { paddingTop: insets.top + 12 }]}>
      <Text style={styles.title}>{title}</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  header: {
    backgroundColor: '#0f172a',
    paddingHorizontal: 20,
    paddingBottom: 12,
  },
  title: {
    fontFamily: 'Inter-SemiBold',
    fontSize: 24,
    color: '#f8fafc',
  },
});
```

Do not hardcode the status bar height (`44`, `48`, `20`). Every device is different. `insets.top` is always correct.

---

## StyleSheet.create vs Inline Objects

```typescript
// Every render: allocates a new object, new reference
<View style={{ backgroundColor: '#0f172a', padding: 16 }} />

// StyleSheet.create: runs once at module load, registered with the native
// layout engine, passed around as an integer ID
const styles = StyleSheet.create({
  container: { backgroundColor: '#0f172a', padding: 16 },
});
<View style={styles.container} />
```

`StyleSheet.create` runs at module initialization. The object is validated against the known style properties, frozen, and registered with the native side. What gets passed to the native thread is an integer (the style ID), not a serialized object.

Inline style objects re-create on every render. This matters most in list items: a `FlatList` with 200 items and inline styles is re-creating 200 objects per render cycle. Use `StyleSheet.create` for all static styles.

For dynamic styles (driven by state or animation values), inline objects are unavoidable — but combine them with static StyleSheet styles using an array:

```typescript
<View style={[styles.card, { backgroundColor: pressed ? '#1e293b' : '#0f172a' }]} />
```

Style arrays are merged left-to-right; later entries override earlier ones.

---

## NativeWind v4

NativeWind 4 compiles Tailwind utility classes to React Native StyleSheet objects at build time. The `className` prop works on all core RN components via a Babel transform.

The setup requires the Metro plugin (see Module 01) and a `global.css`:

```css
/* global.css */
@tailwind base;
@tailwind components;
@tailwind utilities;
```

For custom components (not part of React Native's core), you must tell NativeWind how to pass styles through:

```typescript
import { cssInterop } from 'nativewind';
import { LinearGradient } from 'expo-linear-gradient';

// Now LinearGradient accepts className
cssInterop(LinearGradient, { className: 'style' });

// Usage
<LinearGradient
  className="rounded-2xl p-4"
  colors={['#6366f1', '#4f46e5']}
/>
```

Dark mode uses the `colorScheme` from the OS:

```typescript
import { useColorScheme } from 'nativewind';

function ThemedCard() {
  const { colorScheme } = useColorScheme();
  return (
    <View className="bg-white dark:bg-slate-900 rounded-2xl p-4">
      <Text className="text-slate-900 dark:text-slate-100">
        {colorScheme === 'dark' ? 'Dark mode' : 'Light mode'}
      </Text>
    </View>
  );
}
```

One important caveat: NativeWind does not support all Tailwind classes. Anything involving CSS features that don't exist in Yoga (grid, transforms that require a stacking context, pseudo-elements) is silently ignored. Stick to spacing, colors, borders, shadows, and typography utilities.

---

## Pressable vs TouchableOpacity

`TouchableOpacity` is a legacy component from the bridge era. It runs the opacity animation on the JS thread through the bridge, causing visible stutter on busy screens.

`Pressable` is the modern replacement. The `pressed` state is computed on the native thread, and the feedback is composable:

```typescript
import { Pressable, Text } from 'react-native';

<Pressable
  onPress={handlePress}
  android_ripple={{ color: '#6366f120', borderless: false }}
  style={({ pressed }) => [
    styles.button,
    pressed && styles.buttonPressed,
  ]}
>
  {({ pressed }) => (
    <Text style={[styles.label, pressed && styles.labelPressed]}>
      Add Transaction
    </Text>
  )}
</Pressable>
```

`android_ripple` gives you the Material ripple effect that Android users expect. iOS handles its own press feedback through the `pressed` state prop — typically a slight opacity reduction or background color change.

The `hitSlop` prop extends the touchable area beyond the visual bounds without changing layout:

```typescript
<Pressable
  hitSlop={{ top: 8, bottom: 8, left: 12, right: 12 }}
  onPress={handleClose}
>
  <X size={20} color="#94a3b8" />
</Pressable>
```

---

## Reanimated 3 Basics

React Native Reanimated 3 runs animations on the **UI thread** via JSI, entirely bypassing the JS thread. This means animations continue at 60/120fps even when the JS thread is busy processing a network response.

The core primitives:

- `useSharedValue(initial)` — a value that lives on the UI thread; JS can read/write it
- `useAnimatedStyle(() => ({ ... }))` — a style object derived from shared values; runs on UI thread
- `withTiming(toValue, { duration, easing })` — animate a shared value over time
- `withSpring(toValue, { mass, stiffness, damping })` — spring physics animation

```typescript
import Animated, { useSharedValue, useAnimatedStyle, withSpring } from 'react-native-reanimated';

function ExpandableCard() {
  const height = useSharedValue(80);
  const expanded = useSharedValue(false);

  const animatedStyle = useAnimatedStyle(() => ({
    height: height.value,
    overflow: 'hidden',
  }));

  function toggle() {
    expanded.value = !expanded.value;
    height.value = withSpring(expanded.value ? 200 : 80, {
      mass: 1,
      stiffness: 120,
      damping: 15,
    });
  }

  return (
    <Pressable onPress={toggle}>
      <Animated.View style={[styles.card, animatedStyle]}>
        <Text style={styles.cardTitle}>WealthPilot Summary</Text>
      </Animated.View>
    </Pressable>
  );
}
```

The `Animated.View` (from `react-native-reanimated`, not from `react-native`) is required when applying `useAnimatedStyle`. The `Animated.View` from the core `react-native` package uses the legacy animation system and will not accept Reanimated styles.

---

## Code Snippet 1 — `TransactionCard`

```typescript
import React, { useCallback } from 'react';
import { StyleSheet, Pressable, View, Text } from 'react-native';
import { router } from 'expo-router';

export type Transaction = {
  id: string;
  amountPaise: number;
  merchant: string;
  category: string;
  categoryColor: string;
  createdAt: Date;
  type: 'debit' | 'credit';
};

export function formatPaise(paise: number): string {
  const rupees = Math.abs(Math.floor(paise / 100));
  const decimals = Math.abs(paise % 100);
  const formatted = new Intl.NumberFormat('en-IN', {
    maximumFractionDigits: 0,
  }).format(rupees);
  const paiseStr = decimals.toString().padStart(2, '0');
  return `₹${formatted}.${paiseStr}`;
}

type Props = {
  transaction: Transaction;
};

export function TransactionCard({ transaction }: Props) {
  const handlePress = useCallback(() => {
    router.push({ pathname: '/transaction/[id]', params: { id: transaction.id } });
  }, [transaction.id]);

  const isDebit = transaction.type === 'debit';
  const amountDisplay = `${isDebit ? '-' : '+'}${formatPaise(transaction.amountPaise)}`;

  const dateDisplay = transaction.createdAt.toLocaleDateString('en-IN', {
    day: 'numeric',
    month: 'short',
    year: undefined,
  });

  return (
    <Pressable
      onPress={handlePress}
      android_ripple={{ color: '#6366f115', borderless: false }}
      style={({ pressed }) => [styles.card, pressed && styles.cardPressed]}
    >
      <View style={styles.left}>
        <View style={[styles.categoryChip, { backgroundColor: transaction.categoryColor + '20' }]}>
          <Text style={[styles.categoryText, { color: transaction.categoryColor }]}>
            {transaction.category}
          </Text>
        </View>
        <Text style={styles.merchant} numberOfLines={1}>
          {transaction.merchant}
        </Text>
        <Text style={styles.date}>{dateDisplay}</Text>
      </View>
      <Text style={[styles.amount, isDebit ? styles.debit : styles.credit]}>
        {amountDisplay}
      </Text>
    </Pressable>
  );
}

const styles = StyleSheet.create({
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    backgroundColor: '#1e293b',
    borderRadius: 12,
    paddingHorizontal: 16,
    paddingVertical: 14,
    marginHorizontal: 16,
    marginVertical: 4,
  },
  cardPressed: {
    opacity: 0.8,
    backgroundColor: '#263548',
  },
  left: {
    flex: 1,
    marginRight: 12,
  },
  categoryChip: {
    alignSelf: 'flex-start',
    borderRadius: 6,
    paddingHorizontal: 8,
    paddingVertical: 2,
    marginBottom: 4,
  },
  categoryText: {
    fontFamily: 'Inter-Medium',
    fontSize: 11,
  },
  merchant: {
    fontFamily: 'Inter-Medium',
    fontSize: 15,
    color: '#f8fafc',
  },
  date: {
    fontFamily: 'Inter-Regular',
    fontSize: 12,
    color: '#64748b',
    marginTop: 2,
  },
  amount: {
    fontFamily: 'Inter-SemiBold',
    fontSize: 16,
  },
  debit: {
    color: '#f87171',
  },
  credit: {
    color: '#4ade80',
  },
});
```

---

## Code Snippet 2 — `AnimatedTransactionCard` with swipe-to-delete

```typescript
import React, { useCallback } from 'react';
import { StyleSheet, View, Text } from 'react-native';
import Animated, {
  useSharedValue,
  useAnimatedStyle,
  withSpring,
  withTiming,
  runOnJS,
} from 'react-native-reanimated';
import { Gesture, GestureDetector } from 'react-native-gesture-handler';
import { router } from 'expo-router';
import { Transaction, formatPaise } from './TransactionCard';

const SWIPE_THRESHOLD = -80;
const DELETE_THRESHOLD = -200;
const CARD_HEIGHT = 72;

type Props = {
  transaction: Transaction;
  onDelete: (id: string) => void;
  index: number;
};

export function AnimatedTransactionCard({ transaction, onDelete, index }: Props) {
  const translateX = useSharedValue(0);
  const cardHeight = useSharedValue(CARD_HEIGHT);
  const opacity = useSharedValue(1);

  const triggerDelete = useCallback(
    (id: string) => {
      onDelete(id);
    },
    [onDelete],
  );

  const panGesture = Gesture.Pan()
    .activeOffsetX([-10, 10])
    .onUpdate((event) => {
      if (event.translationX <= 0) {
        translateX.value = Math.max(event.translationX, -240);
      }
    })
    .onEnd((event) => {
      if (event.translationX < DELETE_THRESHOLD) {
        translateX.value = withTiming(-400, { duration: 200 });
        cardHeight.value = withTiming(0, { duration: 300 });
        opacity.value = withTiming(0, { duration: 200 }, () => {
          runOnJS(triggerDelete)(transaction.id);
        });
      } else if (event.translationX < SWIPE_THRESHOLD) {
        translateX.value = withSpring(SWIPE_THRESHOLD, {
          mass: 1,
          stiffness: 200,
          damping: 20,
        });
      } else {
        translateX.value = withSpring(0, {
          mass: 1,
          stiffness: 200,
          damping: 20,
        });
      }
    });

  const tapGesture = Gesture.Tap()
    .maxDuration(250)
    .onStart(() => {
      if (translateX.value < SWIPE_THRESHOLD / 2) {
        translateX.value = withSpring(0);
      } else {
        runOnJS(router.push)({
          pathname: '/transaction/[id]',
          params: { id: transaction.id },
        });
      }
    });

  const composed = Gesture.Race(panGesture, tapGesture);

  const entryDelay = index * 60;

  const enterStyle = useSharedValue(20);
  const enterOpacity = useSharedValue(0);

  React.useEffect(() => {
    enterStyle.value = withSpring(0, { mass: 1, stiffness: 150, damping: 18 }, undefined);
    enterOpacity.value = withTiming(1, { duration: 300 + entryDelay });
    enterStyle.value = withSpring(0, { mass: 1, stiffness: 150, damping: 18 });
  }, []);

  const cardAnimatedStyle = useAnimatedStyle(() => ({
    transform: [
      { translateX: translateX.value },
      { translateY: enterStyle.value },
    ],
    opacity: opacity.value * enterOpacity.value,
  }));

  const containerStyle = useAnimatedStyle(() => ({
    height: cardHeight.value,
    overflow: 'hidden',
    marginVertical: 4,
  }));

  const isDebit = transaction.type === 'debit';
  const amountDisplay = `${isDebit ? '-' : '+'}${formatPaise(transaction.amountPaise)}`;

  return (
    <Animated.View style={containerStyle}>
      <View style={styles.deleteBackground}>
        <Text style={styles.deleteLabel}>Delete</Text>
      </View>
      <GestureDetector gesture={composed}>
        <Animated.View style={[styles.card, cardAnimatedStyle]}>
          <View style={styles.left}>
            <View style={[styles.categoryChip, { backgroundColor: transaction.categoryColor + '20' }]}>
              <Text style={[styles.categoryText, { color: transaction.categoryColor }]}>
                {transaction.category}
              </Text>
            </View>
            <Text style={styles.merchant} numberOfLines={1}>
              {transaction.merchant}
            </Text>
          </View>
          <Text style={[styles.amount, isDebit ? styles.debit : styles.credit]}>
            {amountDisplay}
          </Text>
        </Animated.View>
      </GestureDetector>
    </Animated.View>
  );
}

const styles = StyleSheet.create({
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    justifyContent: 'space-between',
    backgroundColor: '#1e293b',
    borderRadius: 12,
    paddingHorizontal: 16,
    paddingVertical: 14,
    marginHorizontal: 16,
  },
  deleteBackground: {
    position: 'absolute',
    right: 16,
    top: 0,
    bottom: 0,
    left: 0,
    backgroundColor: '#ef4444',
    borderRadius: 12,
    marginHorizontal: 16,
    justifyContent: 'center',
    alignItems: 'flex-end',
    paddingRight: 20,
  },
  deleteLabel: {
    fontFamily: 'Inter-Medium',
    fontSize: 14,
    color: '#ffffff',
  },
  left: {
    flex: 1,
    marginRight: 12,
  },
  categoryChip: {
    alignSelf: 'flex-start',
    borderRadius: 6,
    paddingHorizontal: 8,
    paddingVertical: 2,
    marginBottom: 4,
  },
  categoryText: {
    fontFamily: 'Inter-Medium',
    fontSize: 11,
  },
  merchant: {
    fontFamily: 'Inter-Medium',
    fontSize: 15,
    color: '#f8fafc',
  },
  amount: {
    fontFamily: 'Inter-SemiBold',
    fontSize: 16,
  },
  debit: {
    color: '#f87171',
  },
  credit: {
    color: '#4ade80',
  },
});
```

---

## Debugging

**`StyleSheet.create` doesn't throw, but styles are silently wrong:** React Native silently ignores unknown style properties and invalid values. If `borderRadius` isn't appearing, check if the parent `View` is clipping with `overflow: 'hidden'`. If `position: 'absolute'` isn't working, check that the parent has `position: 'relative'` (the default) and a measured height.

**Reanimated worklet error `Tried to synchronously call a non-worklet function on the UI thread`:** Any function called inside `useAnimatedStyle`, `useAnimatedGestureHandler`, or directly from a worklet must itself be annotated as a worklet (via `'worklet'` directive) or called with `runOnJS`. Regular JS functions (including store setters, `router.push`) must use `runOnJS`.

**Safe area insets are all zero on Android:** `SafeAreaProvider` must be rendered before `useSafeAreaInsets` is called. If you're seeing zeros, the Provider is likely missing from the root or the component calling the hook is rendered outside the Provider tree.

**NativeWind `className` prop gives TypeScript error on a custom component:** NativeWind's `cssInterop` does not add `className` to the component's TypeScript types. Extend the props type manually: `type Props = { className?: string; ... }`.

**`Gesture.Pan()` conflicts with `ScrollView`:** By default, `Pan` and `ScrollView` both want to claim the gesture. Wrap the scrollable content in a `NativeViewGestureHandler` from `react-native-gesture-handler` and use `Gesture.Simultaneous` or `simultaneousHandlers` to coordinate them.

---

## Checkpoint

1. React Native's `flex: 1` and CSS's `flex: 1` behave differently. What is the key precondition for `flex: 1` to cause a component to fill available space in React Native?
2. Why should you never hardcode `paddingTop: 44` for the status bar? What is the correct approach, and which library provides it?
3. `StyleSheet.create` registers styles as integer IDs on the native side. What practical performance implication does this have for a `FlatList` rendering 500 items vs using inline style objects?
4. A teammate adds `className="bg-indigo-500 grid grid-cols-2"` to a `View` with NativeWind. `bg-indigo-500` works, but `grid` and `grid-cols-2` have no effect. Why?
5. What is `android_ripple` on `Pressable` and what happens if you omit it on Android? Is there an iOS equivalent?
6. In the `AnimatedTransactionCard`, `runOnJS(triggerDelete)(transaction.id)` is used instead of calling `onDelete` directly. Why is `runOnJS` required here?
7. `Animated.View` from `react-native-reanimated` and `Animated.View` from `react-native` are both named `Animated.View`. What breaks if you accidentally use the core RN one with a `useAnimatedStyle` hook?
8. The `formatPaise` function uses `Intl.NumberFormat('en-IN')`. What would change in the output if you passed `'en-US'` instead, and why does this matter for Indian users reading account balances?
