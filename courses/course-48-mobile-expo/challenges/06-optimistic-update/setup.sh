#!/usr/bin/env bash
set -euo pipefail

WORK="${HOME}/.kube-dojo-work/course-48/06-optimistic-update"
mkdir -p "${WORK}/src"
mkdir -p "${WORK}/__tests__"

# ── package.json ─────────────────────────────────────────────────────────────
cat > "${WORK}/package.json" << 'EOF'
{
  "name": "06-optimistic-update",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "test": "jest"
  },
  "dependencies": {
    "@tanstack/react-query": "5.62.0"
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
if [ ! -f "${WORK}/src/useCategorizeTx.ts" ]; then
  cat > "${WORK}/src/useCategorizeTx.ts" << 'EOF'
import { QueryClient, UseMutationOptions } from '@tanstack/react-query';

export interface Transaction {
  id: string;
  amountPaise: number;
  merchant: string;
  categoryId: string | null;
}

export interface CategorizeTxInput {
  transactionId: string;
  categoryId: string;
}

export type CategorizeApiCall = (input: CategorizeTxInput) => Promise<Transaction>;

export const TRANSACTIONS_QUERY_KEY = ['transactions'] as const;

export function createCategorizeMutation(
  _queryClient: QueryClient,
  _apiCall: CategorizeApiCall
): UseMutationOptions<Transaction, Error, CategorizeTxInput> {
  // TODO: implement onMutate, onError, onSettled with optimistic update + rollback
  return {
    mutationFn: _apiCall,
  };
}
EOF
fi

# ── install deps ─────────────────────────────────────────────────────────────
cd "${WORK}"
if [ ! -d node_modules ]; then
  npm install --silent
fi

echo "Setup complete. Edit src/useCategorizeTx.ts then run verify.sh."
