#!/usr/bin/env bash
set -euo pipefail

WORK="${HOME}/.kube-dojo-work/course-48/08-eas-config-correct"
mkdir -p "${WORK}"

# ── broken-eas.json ──────────────────────────────────────────────────────────
cat > "${WORK}/broken-eas.json" << 'EOF'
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
      "channel": "production"
    }
  },
  "submit": {
    "production": {}
  }
}
EOF

# ── broken-app.config.ts ─────────────────────────────────────────────────────
cat > "${WORK}/broken-app.config.ts" << 'EOF'
export default {
  expo: {
    name: "WealthPilot",
    slug: "wealthpilot",
    version: "1.0.0",
    runtimeVersion: {
      policy: "sdkVersion"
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
EOF

echo "Broken configs planted at ${WORK}."
echo "Audit broken-eas.json and broken-app.config.ts, find the 3 bugs."
echo "Write your fixes to fixed-eas.json and fixed-app.config.ts."
echo "Then read solution.md to verify your findings and claim the flag."
