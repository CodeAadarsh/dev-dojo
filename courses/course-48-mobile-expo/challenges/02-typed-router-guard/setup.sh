#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/course-48/02-typed-router-guard"
mkdir -p "$WORK_DIR/src" "$WORK_DIR/__tests__" "$WORK_DIR/__mocks__"

# ── package.json ──────────────────────────────────────────────────────────────
cat > "$WORK_DIR/package.json" << 'EOF'
{
  "name": "02-typed-router-guard",
  "version": "1.0.0",
  "private": true,
  "scripts": {
    "test": "jest"
  },
  "devDependencies": {
    "typescript": "5.7.2",
    "jest": "29.7.0",
    "ts-jest": "29.2.5",
    "@types/jest": "29.5.14",
    "@types/node": "22.10.1"
  },
  "jest": {
    "preset": "ts-jest",
    "testEnvironment": "node",
    "moduleNameMapper": {
      "^expo-router$": "<rootDir>/__mocks__/expo-router.js"
    }
  }
}
EOF

# ── tsconfig.json ─────────────────────────────────────────────────────────────
cat > "$WORK_DIR/tsconfig.json" << 'EOF'
{
  "compilerOptions": {
    "target": "ES2020",
    "module": "commonjs",
    "strict": true,
    "esModuleInterop": true,
    "skipLibCheck": true,
    "moduleResolution": "node"
  },
  "include": ["src/**/*", "globals.d.ts"]
}
EOF

# ── globals.d.ts (expo-router type declarations) ──────────────────────────────
cat > "$WORK_DIR/globals.d.ts" << 'EOF'
declare module 'expo-router' {
  export interface Router {
    replace(path: string): void;
    push(path: string): void;
    back(): void;
  }
  export function useRouter(): Router;
  export function usePathname(): string;
  export const router: Router;
}
EOF

# ── __mocks__/expo-router.js ──────────────────────────────────────────────────
cat > "$WORK_DIR/__mocks__/expo-router.js" << 'EOF'
const mockRouter = {
  replace: jest.fn(),
  push: jest.fn(),
  back: jest.fn(),
};

function useRouter() {
  return mockRouter;
}

function usePathname() {
  return '/';
}

function resetMocks() {
  mockRouter.replace.mockClear();
  mockRouter.push.mockClear();
  mockRouter.back.mockClear();
}

module.exports = {
  router: mockRouter,
  useRouter,
  usePathname,
  resetMocks,
};
EOF

# ── src/useAuthGuard.ts (stub) ────────────────────────────────────────────────
cat > "$WORK_DIR/src/useAuthGuard.ts" << 'EOF'
import { useRouter } from 'expo-router';

export interface UseAuthGuardOptions {
  isAuthenticated: boolean | null;
  redirectTo?: string;
}

export interface UseAuthGuardResult {
  isReady: boolean;
}

export function useAuthGuard(options: UseAuthGuardOptions): UseAuthGuardResult {
  throw new Error("implement me");
}
EOF

# ── __tests__/useAuthGuard.test.ts (sample) ───────────────────────────��───────
cat > "$WORK_DIR/__tests__/useAuthGuard.test.ts" << 'EOF'
import { useAuthGuard } from '../src/useAuthGuard';

const { useRouter } = require('../__mocks__/expo-router');

describe('useAuthGuard — sample tests', () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  test('null auth state returns isReady: false', () => {
    const result = useAuthGuard({ isAuthenticated: null });
    expect(result.isReady).toBe(false);
  });

  test('authenticated returns isReady: true', () => {
    const result = useAuthGuard({ isAuthenticated: true });
    expect(result.isReady).toBe(true);
  });
});
EOF

# ── install ───────────────────────────────────────────────────────────────────
cd "$WORK_DIR"
npm install --silent

echo ""
echo "Setup complete!"
echo "Work directory: $WORK_DIR"
echo ""
echo "Edit src/useAuthGuard.ts, then run:"
echo "  npm test          # sample tests"
echo "  bash verify.sh    # TypeScript check + hidden verifier"
