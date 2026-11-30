#!/usr/bin/env bash
set -uo pipefail

WORK="${HOME}/.kube-dojo-work/course-48/05-secure-token-store"
HIDDEN="${WORK}/__tests__/_verify_hidden.test.ts"

fail() { echo "FAIL: $1"; exit 1; }

[ -f "${WORK}/src/tokenStore.ts" ] || fail "src/tokenStore.ts not found — run setup.sh first"

mkdir -p "${WORK}/__tests__"

cat > "${HIDDEN}" << 'TESTEOF'
import * as SecureStore from 'expo-secure-store';
import AsyncStorage from '@react-native-async-storage/async-storage';
import { saveTokens, getAccessToken, getRefreshToken, clearTokens, isAccessTokenExpired } from '../src/tokenStore';

const SS = SecureStore as any;
const AS = AsyncStorage as any;

function makeJwt(exp: number): string {
  const payload = Buffer.from(JSON.stringify({ sub: 'user1', exp })).toString('base64');
  return `eyJhbGciOiJIUzI1NiJ9.${payload}.fakesig`;
}

beforeEach(() => {
  SS._clearStore();
  AS._clearStore();
});

test('saveTokens: refresh token stored in SecureStore', async () => {
  await saveTokens('acc-123', 'ref-456');
  expect(SS.setItemAsync).toHaveBeenCalledTimes(1);
  const [key, value] = SS.setItemAsync.mock.calls[0];
  expect(key).toMatch(/refresh|token/i);
  expect(value).toBe('ref-456');
});

test('saveTokens: refresh token NOT written to AsyncStorage', async () => {
  await saveTokens('acc-123', 'ref-456');
  expect(AS.setItem).not.toHaveBeenCalled();
});

test('getAccessToken returns token after saveTokens', async () => {
  await saveTokens('acc-123', 'ref-456');
  expect(getAccessToken()).toBe('acc-123');
});

test('getAccessToken returns null before saveTokens', () => {
  expect(getAccessToken()).toBeNull();
});

test('getRefreshToken returns stored refresh token', async () => {
  await saveTokens('acc-123', 'ref-456');
  const rt = await getRefreshToken();
  expect(rt).toBe('ref-456');
});

test('clearTokens: access token becomes null', async () => {
  await saveTokens('acc-123', 'ref-456');
  await clearTokens();
  expect(getAccessToken()).toBeNull();
});

test('clearTokens: SecureStore.deleteItemAsync called', async () => {
  await saveTokens('acc-123', 'ref-456');
  SS._clearStore();
  await clearTokens();
  expect(SS.deleteItemAsync).toHaveBeenCalledTimes(1);
});

test('isAccessTokenExpired: returns true for expired token', () => {
  const expiredExp = Math.floor(Date.now() / 1000) - 60;
  const token = makeJwt(expiredExp);
  expect(isAccessTokenExpired(token)).toBe(true);
});

test('isAccessTokenExpired: returns false for valid token', () => {
  const futureExp = Math.floor(Date.now() / 1000) + 60;
  const token = makeJwt(futureExp);
  expect(isAccessTokenExpired(token)).toBe(false);
});
TESTEOF

cd "${WORK}"
npx jest --testPathPattern="_verify_hidden" --no-coverage 2>&1
EXIT_CODE=$?

rm -f "${HIDDEN}"

if [ ${EXIT_CODE} -eq 0 ]; then
  echo ""
  echo "All checks passed. Flag: KUBE{secrets_live_in_the_keychain}"
else
  fail "Tests did not pass. Fix src/tokenStore.ts and retry."
fi
