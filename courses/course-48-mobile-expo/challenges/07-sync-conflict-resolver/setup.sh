#!/usr/bin/env bash
set -euo pipefail

WORK="${HOME}/.kube-dojo-work/course-48/07-sync-conflict-resolver"
mkdir -p "${WORK}/src"
mkdir -p "${WORK}/__tests__"

# ── package.json ─────────────────────────────────────────────────────────────
cat > "${WORK}/package.json" << 'EOF'
{
  "name": "07-sync-conflict-resolver",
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
    "testEnvironment": "node"
  }
}
EOF

# ── tsconfig.json ─────────────────────────────────────────────────────────────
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

# ── stub source file ─────────────────────────────────────────────────────────
if [ ! -f "${WORK}/src/syncResolver.ts" ]; then
  cat > "${WORK}/src/syncResolver.ts" << 'EOF'
export interface TransactionVersion {
  id: string;
  amountPaise: number;
  merchant: string;
  categoryId: string | null;
  note: string | null;
  updatedAt: number;
  fieldTimestamps: Partial<Record<keyof Omit<TransactionVersion, 'id' | 'updatedAt' | 'fieldTimestamps'>, number>>;
}

// Return the version with the later updatedAt. Tie goes to server.
export function resolveLastWriteWins(
  _local: TransactionVersion,
  _server: TransactionVersion
): TransactionVersion {
  throw new Error('Not implemented');
}

// Field-level merge: each field takes the value from the version with the later fieldTimestamp.
// If a field has no fieldTimestamp in either version, use the server value.
// result.updatedAt = Math.max(local.updatedAt, server.updatedAt)
// result.fieldTimestamps = merged (max per field)
export function resolveFieldMerge(
  _local: TransactionVersion,
  _server: TransactionVersion
): TransactionVersion {
  throw new Error('Not implemented');
}

// Returns true if both local and server differ from base independently (true 3-way conflict).
export function hasConflict(
  _base: TransactionVersion,
  _local: TransactionVersion,
  _server: TransactionVersion
): boolean {
  throw new Error('Not implemented');
}
EOF
fi

# ── install deps ─────────────────────────────────────────────────────────────
cd "${WORK}"
if [ ! -d node_modules ]; then
  npm install --silent
fi

echo "Setup complete. Edit src/syncResolver.ts then run verify.sh."
