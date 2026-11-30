#!/usr/bin/env bash
set -euo pipefail

WORK="${HOME}/.kube-dojo-work/course-48/05-secure-token-store"
mkdir -p "${WORK}/src"
mkdir -p "${WORK}/__mocks__/@react-native-async-storage"

# ── package.json ────────────────────────────────────────────────────────────
cat > "${WORK}/package.json" << 'EOF'
{
  "name": "05-secure-token-store",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "test": "jest"
  },
  "devDependencies": {
    "@types/jest": "29.5.14",
    "@types/node": "22.10.1",
    "jest": "29.7.0",
    "ts-jest": "29.2.5",
    "typescript": "5.7.2"
  },
  "jest": {
    "preset": "ts-jest",
    "testEnvironment": "node",
    "moduleNameMapper": {
      "^expo-secure-store$": "<rootDir>/__mocks__/expo-secure-store.js",
      "^@react-native-async-storage/async-storage$": "<rootDir>/__mocks__/@react-native-async-storage/async-storage.js"
    }
  }
}
EOF

# ── tsconfig.json ────────────────────────────────────────────────────────────
cat > "${WORK}/tsconfig.json" << 'EOF'
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "lib": ["ES2020"],
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "outDir": "dist",
    "rootDir": "."
  },
  "include": ["src/**/*", "__tests__/**/*"]
}
EOF

# ── mock: expo-secure-store ──────────────────────────────────────────────────
cat > "${WORK}/__mocks__/expo-secure-store.js" << 'EOF'
const store = new Map();
const setItemAsync = jest.fn(async (key, value) => { store.set(key, value); });
const getItemAsync = jest.fn(async (key) => store.get(key) ?? null);
const deleteItemAsync = jest.fn(async (key) => { store.delete(key); });
function _getStore() { return store; }
function _clearStore() {
  store.clear();
  jest.clearAllMocks();
  setItemAsync.mockImplementation(async (key, value) => { store.set(key, value); });
  getItemAsync.mockImplementation(async (key) => store.get(key) ?? null);
  deleteItemAsync.mockImplementation(async (key) => { store.delete(key); });
}
module.exports = { setItemAsync, getItemAsync, deleteItemAsync, _getStore, _clearStore };
EOF

# ── mock: @react-native-async-storage/async-storage ─────────────────────────
cat > "${WORK}/__mocks__/@react-native-async-storage/async-storage.js" << 'EOF'
const asyncStore = new Map();
const setItem = jest.fn(async (key, value) => { asyncStore.set(key, value); });
const getItem = jest.fn(async (key) => asyncStore.get(key) ?? null);
const removeItem = jest.fn(async (key) => { asyncStore.delete(key); });
function _getStore() { return asyncStore; }
function _clearStore() {
  asyncStore.clear();
  jest.clearAllMocks();
  setItem.mockImplementation(async (key, value) => { asyncStore.set(key, value); });
  getItem.mockImplementation(async (key) => asyncStore.get(key) ?? null);
  removeItem.mockImplementation(async (key) => { asyncStore.delete(key); });
}
module.exports = {
  default: { setItem, getItem, removeItem, _getStore, _clearStore },
  setItem, getItem, removeItem, _getStore, _clearStore
};
EOF

# ── stub source file (student fills this in) ────────────────────────────────
if [ ! -f "${WORK}/src/tokenStore.ts" ]; then
  cat > "${WORK}/src/tokenStore.ts" << 'EOF'
// WealthPilot — Secure Token Store
// TODO: implement saveTokens, getAccessToken, getRefreshToken, clearTokens, isAccessTokenExpired

export async function saveTokens(_accessToken: string, _refreshToken: string): Promise<void> {
  throw new Error('Not implemented');
}

export function getAccessToken(): string | null {
  return null;
}

export async function getRefreshToken(): Promise<string | null> {
  return null;
}

export async function clearTokens(): Promise<void> {
  throw new Error('Not implemented');
}

export function isAccessTokenExpired(_token: string): boolean {
  throw new Error('Not implemented');
}
EOF
fi

# ── install deps ─────────────────────────────────────────────────────────────
cd "${WORK}"
if [ ! -d node_modules ]; then
  npm install --silent
fi

echo "Setup complete. Edit src/tokenStore.ts then run verify.sh."
