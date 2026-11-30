#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/course-48/01-paise-money-math"
HIDDEN_TEST="$WORK_DIR/__hidden_verify__.test.ts"

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK_DIR" ]] || fail "Work directory not found. Run setup.sh first."
[[ -f "$WORK_DIR/src/money.ts" ]] || fail "src/money.ts not found."
[[ -f "$WORK_DIR/package.json" ]] || fail "package.json not found. Run setup.sh first."

cat > "$HIDDEN_TEST" << 'HIDDEN_EOF'
import { addPaise, subtractPaise, multiplyPaise, formatPaise, parsePaise } from './src/money';

describe('paise money math — hidden verifier', () => {
  test('addPaise returns correct integer sum', () => {
    expect(addPaise(10, 20)).toBe(30);
    expect(addPaise(0, 0)).toBe(0);
    expect(addPaise(1000000, 500000)).toBe(1500000);
    expect(Number.isInteger(addPaise(1, 2))).toBe(true);
  });

  test('subtractPaise returns correct integer difference', () => {
    expect(subtractPaise(100, 30)).toBe(70);
    expect(subtractPaise(50, 50)).toBe(0);
    expect(Number.isInteger(subtractPaise(100, 30))).toBe(true);
  });

  test('multiplyPaise rounds with Math.round, no float drift', () => {
    expect(multiplyPaise(100, 1.5)).toBe(150);
    expect(multiplyPaise(33, 3)).toBe(99);
    expect(multiplyPaise(10, 0)).toBe(0);
    expect(Number.isInteger(multiplyPaise(100, 1.5))).toBe(true);
    expect(Number.isInteger(multiplyPaise(33, 3))).toBe(true);
  });

  test('formatPaise — sub-rupee amounts', () => {
    expect(formatPaise(50)).toBe('₹0.50');
    expect(formatPaise(1)).toBe('₹0.01');
    expect(formatPaise(99)).toBe('₹0.99');
  });

  test('formatPaise — round rupee amounts no comma', () => {
    expect(formatPaise(100)).toBe('₹1.00');
    expect(formatPaise(1000)).toBe('₹10.00');
    expect(formatPaise(99900)).toBe('₹999.00');
  });

  test('formatPaise — thousands boundary (3-digit group)', () => {
    expect(formatPaise(100000)).toBe('₹1,000.00');
    expect(formatPaise(999900)).toBe('₹9,999.00');
  });

  test('formatPaise — Indian lakh grouping (2-digit groups above thousands)', () => {
    expect(formatPaise(10000000)).toBe('₹1,00,000.00');
    expect(formatPaise(123456789)).toBe('₹12,34,567.89');
    expect(formatPaise(100000000)).toBe('₹10,00,000.00');
  });

  test('parsePaise strips symbol and commas', () => {
    expect(parsePaise('₹12,34,567.89')).toBe(123456789);
    expect(parsePaise('₹0.50')).toBe(50);
    expect(parsePaise('₹1,000.00')).toBe(100000);
    expect(parsePaise('₹1.00')).toBe(100);
  });

  test('parsePaise round-trips formatPaise', () => {
    const amounts = [50, 100, 100000, 123456789, 10000000];
    for (const amount of amounts) {
      expect(parsePaise(formatPaise(amount))).toBe(amount);
    }
  });
});
HIDDEN_EOF

cd "$WORK_DIR"
npx jest --testPathPattern="__hidden_verify__" --no-coverage 2>&1
EXIT_CODE=$?

rm -f "$HIDDEN_TEST"

if [[ $EXIT_CODE -eq 0 ]]; then
  echo ""
  echo "All checks passed!"
  echo "Flag: KUBE{money_is_integer_paise}"
else
  fail "Tests failed. Keep implementing src/money.ts."
fi
