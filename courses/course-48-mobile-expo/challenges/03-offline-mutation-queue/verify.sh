#!/usr/bin/env bash
# Verifier for "Offline Mutation Queue".
# Writes a hidden test file, runs jest, prints flag only on full pass.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-48/03-offline-mutation-queue"
FLAG='KUBE{offline_first_local_db_is_truth}'
HIDDEN="$WORK/src/_hidden.test.ts"

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ]                              || fail "work dir missing — run setup.sh first"
[ -f "$WORK/src/mutationQueue.ts" ]         || fail "src/mutationQueue.ts not found — run setup.sh first"
[ -d "$WORK/node_modules" ]                 || fail "node_modules missing — cd $WORK && npm install"

cat > "$HIDDEN" << 'TSEOF'
import { createMutationQueue, QueuedMutation } from './mutationQueue';

function delay(ms: number) { return new Promise(r => setTimeout(r, ms)); }

describe('MutationQueue hidden tests', () => {
  let storage: Map<string, QueuedMutation>;

  beforeEach(() => {
    storage = new Map();
  });

  it('enqueue adds item to storage', async () => {
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'id-1', type: 'CREATE_TX', payload: { amountPaise: 1000 } });
    expect(storage.size).toBe(1);
    const item = storage.get('id-1')!;
    expect(item.attempts).toBe(0);
    expect(typeof item.enqueuedAt).toBe('number');
  });

  it('flush calls handler in enqueuedAt order (FIFO)', async () => {
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'first', type: 'A', payload: null });
    await delay(2);
    await q.enqueue({ id: 'second', type: 'B', payload: null });
    await delay(2);
    await q.enqueue({ id: 'third', type: 'C', payload: null });

    const order: string[] = [];
    await q.flush(async (m) => { order.push(m.id); });
    expect(order).toEqual(['first', 'second', 'third']);
  });

  it('flush removes item on handler success', async () => {
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'del-me', type: 'X', payload: null });
    const result = await q.flush(async () => { /* success */ });
    expect(result).toEqual({ succeeded: 1, failed: 0 });
    expect(storage.size).toBe(0);
  });

  it('flush keeps item on handler failure, increments attempts, sets lastError', async () => {
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'fail-me', type: 'Y', payload: null });
    const result = await q.flush(async () => { throw new Error('server 503'); });
    expect(result).toEqual({ succeeded: 0, failed: 1 });
    expect(storage.size).toBe(1);
    const item = storage.get('fail-me')!;
    expect(item.attempts).toBe(1);
    expect(item.lastError).toBe('server 503');
  });

  it('enqueue same id twice keeps only 1 item (idempotency)', async () => {
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'dup', type: 'Z', payload: { a: 1 } });
    await q.enqueue({ id: 'dup', type: 'Z', payload: { a: 2 } });
    expect(storage.size).toBe(1);
    expect(storage.get('dup')!.payload).toEqual({ a: 1 });
  });

  it('flush on empty queue returns { succeeded: 0, failed: 0 }', async () => {
    const q = createMutationQueue(storage);
    const result = await q.flush(async () => {});
    expect(result).toEqual({ succeeded: 0, failed: 0 });
  });

  it('mixed flush: 1 success + 1 failure returns correct counts; failed item remains', async () => {
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'ok', type: 'OK', payload: null });
    await delay(2);
    await q.enqueue({ id: 'bad', type: 'BAD', payload: null });
    const result = await q.flush(async (m) => {
      if (m.id === 'bad') throw new Error('nope');
    });
    expect(result).toEqual({ succeeded: 1, failed: 1 });
    expect(storage.has('ok')).toBe(false);
    expect(storage.has('bad')).toBe(true);
  });

  it('getAll returns items sorted ascending by enqueuedAt', async () => {
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'c', type: 'C', payload: null });
    await delay(2);
    await q.enqueue({ id: 'a', type: 'A', payload: null });
    await delay(2);
    await q.enqueue({ id: 'b', type: 'B', payload: null });
    const all = await q.getAll();
    expect(all.map(x => x.id)).toEqual(['c', 'a', 'b']);
  });
});
TSEOF

cd "$WORK"
if npx jest --testPathPattern _hidden 2>&1; then
  rm -f "$HIDDEN"
  echo
  echo "All checks passed. Submit this flag in the platform:"
  echo
  echo "    $FLAG"
else
  rm -f "$HIDDEN"
  fail "test suite has failures — fix your implementation and retry"
fi
