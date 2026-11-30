# Solution — 08 EAS Configuration Audit

## Bug 1: `preview` profile sends OTA updates to `channel: "production"`

**Broken:**
```json
"preview": {
  "distribution": "internal",
  "channel": "production"
}
```

**Impact:** Any OTA update you publish to the `production` channel is immediately
delivered to preview testers. If a preview build ships to internal testers while a
production OTA is live, testers receive production code — bypassing the preview QA
gate. Conversely, preview OTA updates published to `production` could reach real users.

**Fix:**
```json
"preview": {
  "distribution": "internal",
  "channel": "preview"
}
```

---

## Bug 2: No `production` build profile in `eas.json`

**Broken:** The `build` section only has `development` and `preview`. There is no
`production` profile.

**Impact:** `eas build --profile production` fails with
`Profile "production" not found in eas.json`. You cannot build a store-ready binary.
The `submit.production` block already exists, which makes the gap more confusing.

**Fix:** Add a `production` profile:
```json
"production": {
  "distribution": "store",
  "channel": "production"
}
```

---

## Bug 3: `runtimeVersion: { policy: "sdkVersion" }` breaks OTA continuity on SDK upgrades

**Broken:**
```json
"runtimeVersion": {
  "policy": "sdkVersion"
}
```

**Impact:** Every time you upgrade the Expo SDK (e.g., 51 → 52), the
`runtimeVersion` changes automatically. Any user still running the old binary cannot
receive your new OTA updates — they are silently excluded until they update the app
from the store. This can leave a large fraction of your user base on stale code with
no way to receive critical patches.

**Fix:** Use `"appVersion"` policy so the runtimeVersion is tied to your `version`
field in app.json — which you control explicitly:
```json
"runtimeVersion": {
  "policy": "appVersion"
}
```

---

## Fixed configs

### fixed-eas.json
```json
{
  "cli": { "version": ">= 7.0.0" },
  "build": {
    "development": {
      "developmentClient": true,
      "distribution": "internal",
      "channel": "development"
    },
    "preview": {
      "distribution": "internal",
      "channel": "preview"
    },
    "production": {
      "distribution": "store",
      "channel": "production"
    }
  },
  "submit": {
    "production": {}
  }
}
```

### fixed-app.config.ts
```typescript
export default {
  expo: {
    name: "WealthPilot",
    slug: "wealthpilot",
    version: "1.0.0",
    runtimeVersion: {
      policy: "appVersion"
    },
    updates: {
      url: "https://u.expo.dev/YOUR-PROJECT-ID",
      enabled: true,
      checkAutomatically: "ON_LOAD"
    },
    ios: {
      bundleIdentifier: "com.wealthpilot.app"
    },
    android: {
      package: "com.wealthpilot.app"
    }
  }
};
```

---

Flag: `KUBE{eas_channels_match_runtime_version}`
