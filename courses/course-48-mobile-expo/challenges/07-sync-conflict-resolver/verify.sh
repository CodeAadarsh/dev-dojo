#!/usr/bin/env bash
set -uo pipefail

WORK="${HOME}/.kube-dojo-work/course-48/07-sync-conflict-resolver"
HIDDEN="${WORK}/__tests__/_verify_hidden.test.ts"

fail() { echo "FAIL: $1"; exit 1; }

[ -f "${WORK}/src/syncResolver.ts" ] || fail "src/syncResolver.ts not found — run setup.sh first"

mkdir -p "${WORK}/__tests__"

cat > "${HIDDEN}" << 'TESTEOF'
import {
  TransactionVersion,
  resolveLastWriteWins,
  resolveFieldMerge,
  hasConflict,
} from '../src/syncResolver';

function base(): TransactionVersion {
  return {
    id: 'tx1',
    amountPaise: 50000,
    merchant: 'Swiggy',
    categoryId: null,
    note: null,
    updatedAt: 1000,
    fieldTimestamps: {},
  };
}

// ── resolveLastWriteWins ─────────────────────────────────────────────────────

test('LWW: server newer → returns server', () => {
  const local = { ...base(), updatedAt: 1000 };
  const server = { ...base(), updatedAt: 2000, note: 'server note' };
  expect(resolveLastWriteWins(local, server)).toEqual(server);
});

test('LWW: local newer → returns local', () => {
  const local = { ...base(), updatedAt: 3000, note: 'local note' };
  const server = { ...base(), updatedAt: 2000 };
  expect(resolveLastWriteWins(local, server)).toEqual(local);
});

test('LWW: tie → returns server', () => {
  const local = { ...base(), updatedAt: 1500, note: 'local note' };
  const server = { ...base(), updatedAt: 1500, note: 'server note' };
  expect(resolveLastWriteWins(local, server)).toEqual(server);
});

// ── resolveFieldMerge ────────────────────────────────────────────────────────

test('FieldMerge: different fields edited — both changes preserved', () => {
  const local: TransactionVersion = {
    ...base(),
    note: 'my note',
    updatedAt: 2000,
    fieldTimestamps: { note: 2000 },
  };
  const server: TransactionVersion = {
    ...base(),
    categoryId: 'food',
    updatedAt: 1800,
    fieldTimestamps: { categoryId: 1800 },
  };
  const result = resolveFieldMerge(local, server);
  expect(result.note).toBe('my note');
  expect(result.categoryId).toBe('food');
});

test('FieldMerge: same field edited on both sides — later fieldTimestamp wins', () => {
  const local: TransactionVersion = {
    ...base(),
    note: 'local note',
    updatedAt: 2000,
    fieldTimestamps: { note: 2000 },
  };
  const server: TransactionVersion = {
    ...base(),
    note: 'server note',
    updatedAt: 1800,
    fieldTimestamps: { note: 2500 },
  };
  const result = resolveFieldMerge(local, server);
  expect(result.note).toBe('server note');
});

test('FieldMerge: field with no fieldTimestamp on either side → server value', () => {
  const local: TransactionVersion = {
    ...base(),
    merchant: 'Local Merchant',
    updatedAt: 2000,
    fieldTimestamps: {},
  };
  const server: TransactionVersion = {
    ...base(),
    merchant: 'Server Merchant',
    updatedAt: 1800,
    fieldTimestamps: {},
  };
  const result = resolveFieldMerge(local, server);
  expect(result.merchant).toBe('Server Merchant');
});

test('FieldMerge: result.updatedAt = Math.max(local.updatedAt, server.updatedAt)', () => {
  const local: TransactionVersion = { ...base(), updatedAt: 3000, fieldTimestamps: {} };
  const server: TransactionVersion = { ...base(), updatedAt: 1500, fieldTimestamps: {} };
  const result = resolveFieldMerge(local, server);
  expect(result.updatedAt).toBe(3000);
});

// ── hasConflict ───────────────────────────────────────────────────────────────

test('hasConflict: only local changed → false', () => {
  const b = base();
  const local = { ...b, updatedAt: 2000 };
  const server = { ...b };
  expect(hasConflict(b, local, server)).toBe(false);
});

test('hasConflict: only server changed → false', () => {
  const b = base();
  const local = { ...b };
  const server = { ...b, updatedAt: 2000 };
  expect(hasConflict(b, local, server)).toBe(false);
});

test('hasConflict: both changed with different timestamps → true', () => {
  const b = base();
  const local = { ...b, updatedAt: 2000, note: 'local note' };
  const server = { ...b, updatedAt: 1800, categoryId: 'food' };
  expect(hasConflict(b, local, server)).toBe(true);
});
TESTEOF

cd "${WORK}"
npx jest --testPathPattern="_verify_hidden" --no-coverage 2>&1
EXIT_CODE=$?

rm -f "${HIDDEN}"

if [ ${EXIT_CODE} -eq 0 ]; then
  echo ""
  echo "All checks passed. Flag: KUBE{last_write_wins_no_data_loss}"
else
  fail "Tests did not pass. Fix src/syncResolver.ts and retry."
fi
