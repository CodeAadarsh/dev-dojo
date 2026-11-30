#!/usr/bin/env bash
set -uo pipefail

WORK="${HOME}/.kube-dojo-work/course-48/06-optimistic-update"
HIDDEN="${WORK}/__tests__/_verify_hidden.test.ts"

fail() { echo "FAIL: $1"; exit 1; }

[ -f "${WORK}/src/useCategorizeTx.ts" ] || fail "src/useCategorizeTx.ts not found — run setup.sh first"

mkdir -p "${WORK}/__tests__"

cat > "${HIDDEN}" << 'TESTEOF'
import { QueryClient } from '@tanstack/react-query';
import {
  createCategorizeMutation,
  Transaction,
  TRANSACTIONS_QUERY_KEY,
} from '../src/useCategorizeTx';

const tx1: Transaction = { id: 'tx1', amountPaise: 50000, merchant: 'Zomato', categoryId: null };
const tx2: Transaction = { id: 'tx2', amountPaise: 120000, merchant: 'BigBasket', categoryId: null };

function makeQC() {
  return new QueryClient({
    defaultOptions: { queries: { retry: false }, mutations: { retry: false } },
  });
}

test('onMutate: optimistically updates matching transaction in cache', async () => {
  const qc = makeQC();
  qc.setQueryData(TRANSACTIONS_QUERY_KEY, [tx1, tx2]);
  const mockApi = jest.fn().mockResolvedValue({ ...tx1, categoryId: 'food' });
  const opts = createCategorizeMutation(qc, mockApi);
  await opts.onMutate!({ transactionId: 'tx1', categoryId: 'food' });
  const after = qc.getQueryData<Transaction[]>(TRANSACTIONS_QUERY_KEY);
  expect(after?.find(t => t.id === 'tx1')?.categoryId).toBe('food');
  expect(after?.find(t => t.id === 'tx2')?.categoryId).toBeNull();
});

test('onMutate: returns context with previousData matching original cache', async () => {
  const qc = makeQC();
  qc.setQueryData(TRANSACTIONS_QUERY_KEY, [tx1, tx2]);
  const mockApi = jest.fn().mockResolvedValue({ ...tx1, categoryId: 'food' });
  const opts = createCategorizeMutation(qc, mockApi);
  const ctx = await opts.onMutate!({ transactionId: 'tx1', categoryId: 'food' });
  expect((ctx as any)?.previousData).toEqual([tx1, tx2]);
});

test('onError: restores previousData on failure', async () => {
  const qc = makeQC();
  qc.setQueryData(TRANSACTIONS_QUERY_KEY, [tx1, tx2]);
  const mockApi = jest.fn().mockRejectedValue(new Error('API down'));
  const opts = createCategorizeMutation(qc, mockApi);
  const ctx = await opts.onMutate!({ transactionId: 'tx1', categoryId: 'food' });
  await opts.onError!(new Error('API down'), { transactionId: 'tx1', categoryId: 'food' }, ctx);
  const after = qc.getQueryData<Transaction[]>(TRANSACTIONS_QUERY_KEY);
  expect(after?.find(t => t.id === 'tx1')?.categoryId).toBeNull();
  expect(after).toEqual([tx1, tx2]);
});

test('onSettled: invalidates the transactions query', async () => {
  const qc = makeQC();
  qc.setQueryData(TRANSACTIONS_QUERY_KEY, [tx1, tx2]);
  const mockApi = jest.fn().mockResolvedValue({ ...tx1, categoryId: 'food' });
  const opts = createCategorizeMutation(qc, mockApi);
  await opts.onMutate!({ transactionId: 'tx1', categoryId: 'food' });
  await opts.onSettled!(
    { ...tx1, categoryId: 'food' },
    null,
    { transactionId: 'tx1', categoryId: 'food' },
    undefined
  );
  const state = qc.getQueryState(TRANSACTIONS_QUERY_KEY);
  expect(state?.isInvalidated || state?.fetchStatus !== 'idle' || state?.status === 'pending').toBe(true);
});

test('onMutate with empty cache: previousData is undefined, cache becomes []', async () => {
  const qc = makeQC();
  const mockApi = jest.fn().mockResolvedValue({ ...tx1, categoryId: 'food' });
  const opts = createCategorizeMutation(qc, mockApi);
  const ctx = await opts.onMutate!({ transactionId: 'tx1', categoryId: 'food' });
  expect((ctx as any)?.previousData).toBeUndefined();
  const after = qc.getQueryData<Transaction[]>(TRANSACTIONS_QUERY_KEY);
  expect(after).toEqual([]);
});

test('TypeScript compiles without errors', async () => {
  const { execSync } = require('child_process');
  expect(() => execSync('npx tsc --noEmit', { cwd: __dirname + '/..', stdio: 'pipe' })).not.toThrow();
});
TESTEOF

cd "${WORK}"
npx jest --testPathPattern="_verify_hidden" --no-coverage 2>&1
EXIT_CODE=$?

rm -f "${HIDDEN}"

if [ ${EXIT_CODE} -eq 0 ]; then
  echo ""
  echo "All checks passed. Flag: KUBE{optimistic_ui_rollback_on_failure}"
else
  fail "Tests did not pass. Fix src/useCategorizeTx.ts and retry."
fi
