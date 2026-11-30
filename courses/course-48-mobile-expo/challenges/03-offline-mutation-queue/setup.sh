#!/usr/bin/env bash
# Plants the "Offline Mutation Queue" starter project.
# Idempotent — re-running overwrites sources but does not delete node_modules.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-48/03-offline-mutation-queue"
mkdir -p "$WORK/src"

# ── package.json ──────────────────────────────────────────────────────────────
cat > "$WORK/package.json" << 'EOF'
{
  "name": "03-offline-mutation-queue",
  "version": "1.0.0",
  "private": true,
  "scripts": { "test": "jest" },
  "devDependencies": {
    "typescript": "5.7.2",
    "jest": "29.7.0",
    "ts-jest": "29.2.5",
    "@types/jest": "29.5.14",
    "@types/node": "22.10.1"
  },
  "jest": {
    "preset": "ts-jest",
    "testEnvironment": "node"
  }
}
EOF

# ── tsconfig.json ─────────────────────────────────────────────────────────────
cat > "$WORK/tsconfig.json" << 'EOF'
{
  "compilerOptions": {
    "target": "ES2022",
    "module": "CommonJS",
    "moduleResolution": "node",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "outDir": "dist"
  },
  "include": ["src"]
}
EOF

# ── src/mutationQueue.ts (stub) ───────────────────────────────────────────────
cat > "$WORK/src/mutationQueue.ts" << 'EOF'
export interface QueuedMutation {
  id: string;
  type: string;
  payload: unknown;
  enqueuedAt: number;
  attempts: number;
  lastError?: string;
}

export interface FlushResult {
  succeeded: number;
  failed: number;
}

export interface MutationQueueStore {
  enqueue(mutation: Omit<QueuedMutation, 'enqueuedAt' | 'attempts'>): Promise<void>;
  flush(handler: (m: QueuedMutation) => Promise<void>): Promise<FlushResult>;
  getAll(): Promise<QueuedMutation[]>;
  remove(id: string): Promise<void>;
  clear(): Promise<void>;
}

export function createMutationQueue(storage: Map<string, QueuedMutation>): MutationQueueStore {
  throw new Error("implement me");
}
EOF

# ── src/mutationQueue.sample.test.ts (visible) ───────────────────────────────
cat > "$WORK/src/mutationQueue.sample.test.ts" << 'EOF'
import { createMutationQueue, QueuedMutation } from './mutationQueue';

describe('MutationQueue sample', () => {
  it('enqueues a mutation and getAll returns it', async () => {
    const storage = new Map<string, QueuedMutation>();
    const q = createMutationQueue(storage);

    await q.enqueue({ id: 'abc-123', type: 'CREATE_TRANSACTION', payload: { amountPaise: 5000 } });

    const all = await q.getAll();
    expect(all).toHaveLength(1);
    expect(all[0].id).toBe('abc-123');
    expect(all[0].attempts).toBe(0);
  });

  it('flush removes item on handler success', async () => {
    const storage = new Map<string, QueuedMutation>();
    const q = createMutationQueue(storage);
    await q.enqueue({ id: 'xyz-456', type: 'UPDATE_TRANSACTION', payload: { categoryId: 'food' } });

    const result = await q.flush(async () => { /* success */ });
    expect(result).toEqual({ succeeded: 1, failed: 0 });
    expect(await q.getAll()).toHaveLength(0);
  });
});
EOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : implement createMutationQueue in src/mutationQueue.ts"
echo
echo "Prerequisites  :"
echo "  cd $WORK && npm install"
echo
echo "Run sample test:"
echo "  cd $WORK && npx jest --testPathPattern sample"
echo
echo "Verify + flag  :"
echo "  bash courses/course-48-mobile-expo/challenges/03-offline-mutation-queue/verify.sh"
