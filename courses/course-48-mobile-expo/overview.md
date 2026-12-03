# Mobile with Expo & React Native — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 18-24 h  
> **Prerequisites:** TypeScript/React fluency, Next.js App Router experience, Node 20+, npm/npx  
> **Topics:** mobile, react-native, expo, typescript, offline-first, eas

---

## About This Course

Ship a production React Native app using Expo — the explicit 'mobile next' step for a TypeScript/Next.js developer. Covers the new architecture (Fabric/TurboModules/JSI), Expo Router (file-based routing analogous to Next.js App Router), UI + gestures, TanStack Query + expo-sqlite/Drizzle for offline-first data, secure storage, auth (PKCE), push notifications, FlashList performance, and EAS Build/Submit — all grounded in an Indian fintech context (INR as integer paise, UPI, WealthPilot).

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Expo Mental Model

> **Module 01 · Course 48** — You ship Next.js apps daily: Webpack bundles JS, Node serves it, the browser renders it. Mobile flips every assumption. This module maps the React Native + Expo stack onto concepts you already own — and closes the gap where the analogy breaks.

### Module 02: Expo Router and Navigation

> **Module 02 · Course 48** — You already know Next.js App Router: `app/page.tsx` is a route, `app/layout.tsx` wraps it, `[id]` is a dynamic segment. Expo Router is the same idea compiled down to native navigation stacks. This module maps every App Router concept to its mobile equivalent — and covers the gaps where the analogy runs out.

### Module 03: UI and Styling

> **Module 03 · Course 48** — On the web you have a viewport, `px`, grid, and `overflow: scroll`. On mobile you have a device with a notch, density-independent points, and a layout engine that only knows flexbox column. This module maps your CSS instincts to what React Native actually does — and fills in the gaps where the analogy breaks completely.

### Module 04: State and Data

> **Module 04 · Course 48** — On the web, your data fetching lives in `getServerSideProps` or React Server Components. On mobile there is no server rendering — every screen is a client, and the client owns its data lifecycle. This module covers TanStack Query v5 on mobile, Drizzle + expo-sqlite for offline-first storage, and the WealthPilot money model that keeps paise arithmetic exact.

### Module 05: Offline-First Architecture

Mobile apps live in a world where connectivity is a privilege, not a guarantee. 2G in rural India, the Mumbai Metro tunnel, airplane mode — your app must work before the network ever appears. This module builds the mental model and the concrete machinery for offline-first WealthPilot.

### Module 06: Native Capabilities and Security

WealthPilot stores account balances, transaction history, bank names, and authentication tokens — data that is valuable to attackers and regulated by compliance frameworks. Getting security wrong here isn't a UX bug; it's a data breach. This module covers the iOS Keychain, Android Keystore, biometric auth, and the permissions model, all through the lens of a financial app.

### Module 07: Auth and Push Notifications

Authentication on mobile is structurally different from web — no HttpOnly cookies, no server-side session, and a threat model where the binary itself is in attacker hands. This module implements PKCE OAuth for WealthPilot, token refresh with race-condition safety, and push notifications that drive users back to the right transaction screen.

### Module 08: Performance and Shipping

A WealthPilot user might have 3 years of transactions — 10,000+ rows. If your transaction list takes 2 seconds to render or jank on scroll, the app feels broken regardless of how correct the underlying data is. This module covers virtualization, re-render auditing, Hermes profiling, and the full EAS build/submit/OTA pipeline.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Paise Money Math | Easy | verifier | 25 min | 20 pts |
| 2 | Typed Router Auth Guard | Medium | verifier | 35 min | 30 pts |
| 3 | Offline Mutation Queue | Hard | verifier | 60 min | 50 pts |
| 4 | FlatList Performance Audit | Medium | discovery | 20 min | 25 pts |
| 5 | Secure Token Store | Medium | verifier | 35 min | 30 pts |
| 6 | Optimistic Update with Rollback | Hard | verifier | 55 min | 50 pts |
| 7 | Sync Conflict Resolver | Hard | verifier | 60 min | 50 pts |
| 8 | EAS Configuration Audit | Medium | discovery | 25 min | 25 pts |

### Challenge Objectives

**1. Paise Money Math:** Implement a money module for INR stored as integer paise that never uses floats, with Indian digit grouping (lakh/crore).
**2. Typed Router Auth Guard:** Implement an auth-gate hook for Expo Router that redirects unauthenticated users, verified by TypeScript compilation and unit tests with a mocked router.
**3. Offline Mutation Queue:** Implement an offline mutation queue that persists operations, flushes in order, deduplicates by idempotency key, and handles failed flushes.
**4. FlatList Performance Audit:** Identify all 4 performance bugs in a provided slow FlatList component: missing keyExtractor, inline renderItem, anonymous style objects, missing React.memo.
**5. Secure Token Store:** Implement a token manager that stores refresh tokens in SecureStore and access tokens in memory, asserting no secret is ever written to AsyncStorage.
**6. Optimistic Update with Rollback:** Implement optimistic update for a 'categorize transaction' action with TanStack Query v5, with correct rollback on error.
**7. Sync Conflict Resolver:** Implement last-write-wins and field-level merge resolver for syncing local vs server transaction edits.
**8. EAS Configuration Audit:** Identify 3 misconfigurations in a broken eas.json + app.config.ts: wrong channels, missing prod profile, OTA runtime-version mismatch.

---

## Suggested Learning Order

```
Module 1: The Expo Mental Model
  ↓
Module 2: Expo Router and Navigation
  ↓
Module 3: UI and Styling
  ↓
Module 4: State and Data
  ↓
Module 5: Offline-First Architecture
  ↓
Module 6: Native Capabilities and Security
  ↓
Module 7: Auth and Push Notifications
  ↓
Module 8: Performance and Shipping
  ↓
Challenge 1: Paise Money Math
  ↓
Challenge 2: Typed Router Auth Guard
  ↓
Challenge 3: Offline Mutation Queue
  ↓
Challenge 4: FlatList Performance Audit
  ↓
Challenge 5: Secure Token Store
  ↓
Challenge 6: Optimistic Update with Rollback
  ↓
Challenge 7: Sync Conflict Resolver
  ↓
Challenge 8: EAS Configuration Audit
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
