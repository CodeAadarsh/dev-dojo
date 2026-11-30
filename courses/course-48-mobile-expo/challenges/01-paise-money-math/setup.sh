#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/course-48/01-paise-money-math"
mkdir -p "$WORK_DIR/src" "$WORK_DIR/__tests__"

# ── package.json ──────────────────────────────────────────────────────────────
cat > "$WORK_DIR/package.json" << 'EOF'
{
  "name": "01-paise-money-math",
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
    "testEnvironment": "node"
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
  }
}
EOF

# ── src/money.ts (stub) ───────────────────────────────────────────────────────
cat > "$WORK_DIR/src/money.ts" << 'EOF'
/**
 * WealthPilot money utilities — INR as integer paise.
 * All functions accept and return whole-number paise (1 rupee = 100 paise).
 * No floats cross the boundary between user display and internal storage.
 */

export function addPaise(a: number, b: number): number {
  throw new Error("implement me");
}

export function subtractPaise(a: number, b: number): number {
  throw new Error("implement me");
}

export function multiplyPaise(amount: number, factor: number): number {
  throw new Error("implement me");
}

export function formatPaise(paise: number): string {
  throw new Error("implement me");
}

export function parsePaise(formatted: string): number {
  throw new Error("implement me");
}
EOF

# ── __tests__/money.test.ts (sample, non-hidden) ──────────────────────────────
cat > "$WORK_DIR/__tests__/money.test.ts" << 'EOF'
import { addPaise, subtractPaise, multiplyPaise, formatPaise, parsePaise } from '../src/money';

describe('money module — sample tests', () => {
  test('addPaise sums two paise amounts', () => {
    expect(addPaise(100, 200)).toBe(300);
  });

  test('subtractPaise deducts correctly', () => {
    expect(subtractPaise(500, 200)).toBe(300);
  });

  test('multiplyPaise rounds to integer', () => {
    expect(multiplyPaise(100, 1.5)).toBe(150);
    expect(Number.isInteger(multiplyPaise(100, 1.5))).toBe(true);
  });

  test('formatPaise shows rupees with 2 decimal places', () => {
    expect(formatPaise(100)).toBe('₹1.00');
    expect(formatPaise(50)).toBe('₹0.50');
  });

  test('parsePaise parses formatted string', () => {
    expect(parsePaise('₹1.00')).toBe(100);
    expect(parsePaise('₹0.50')).toBe(50);
  });
});
EOF

# ── install dependencies ──────────────────────────────────────────────────────
cd "$WORK_DIR"
npm install --silent

echo ""
echo "Setup complete!"
echo "Work directory: $WORK_DIR"
echo ""
echo "Edit src/money.ts, then run:"
echo "  npm test          # sample tests"
echo "  bash verify.sh    # hidden verifier"
