#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/course-48/02-typed-router-guard"
HIDDEN_TEST="$WORK_DIR/__hidden_verify__.test.ts"

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK_DIR" ]] || fail "Work directory not found. Run setup.sh first."
[[ -f "$WORK_DIR/src/useAuthGuard.ts" ]] || fail "src/useAuthGuard.ts not found."
[[ -f "$WORK_DIR/package.json" ]] || fail "package.json not found. Run setup.sh first."

# ── TypeScript compilation check ──────────────────────────────────────────────
echo "Checking TypeScript compilation..."
cd "$WORK_DIR"
npx tsc --noEmit 2>&1
TSC_EXIT=$?
[[ $TSC_EXIT -eq 0 ]] || fail "TypeScript compilation failed. Fix type errors first."
echo "TypeScript OK."

# ── Hidden Jest tests ─────────────────────────────────────────────────────────
cat > "$HIDDEN_TEST" << 'HIDDEN_EOF'
import { useAuthGuard } from './src/useAuthGuard';
import { useRouter } from 'expo-router';

describe('useAuthGuard — hidden verifier', () => {
  beforeEach(() => {
    jest.clearAllMocks();
  });

  test('isAuthenticated: true → isReady true, no redirect', () => {
    const router = useRouter();
    const result = useAuthGuard({ isAuthenticated: true });
    expect(result.isReady).toBe(true);
    expect(router.replace).not.toHaveBeenCalled();
  });

  test('isAuthenticated: false → isReady false, redirect to default login', () => {
    const router = useRouter();
    const result = useAuthGuard({ isAuthenticated: false });
    expect(result.isReady).toBe(false);
    expect(router.replace).toHaveBeenCalledTimes(1);
    expect(router.replace).toHaveBeenCalledWith('/(auth)/login');
  });

  test('isAuthenticated: false with custom redirectTo → uses custom path', () => {
    const router = useRouter();
    const result = useAuthGuard({ isAuthenticated: false, redirectTo: '/(auth)/welcome' });
    expect(result.isReady).toBe(false);
    expect(router.replace).toHaveBeenCalledWith('/(auth)/welcome');
  });

  test('isAuthenticated: null → isReady false, no redirect', () => {
    const router = useRouter();
    const result = useAuthGuard({ isAuthenticated: null });
    expect(result.isReady).toBe(false);
    expect(router.replace).not.toHaveBeenCalled();
  });

  test('redirectTo defaults to /(auth)/login when not provided', () => {
    const router = useRouter();
    useAuthGuard({ isAuthenticated: false });
    expect(router.replace).toHaveBeenCalledWith('/(auth)/login');
  });
});
HIDDEN_EOF

npx jest --testPathPattern="__hidden_verify__" --no-coverage 2>&1
JEST_EXIT=$?

rm -f "$HIDDEN_TEST"

if [[ $JEST_EXIT -eq 0 ]]; then
  echo ""
  echo "All checks passed!"
  echo "Flag: KUBE{auth_gates_the_app_not_the_server}"
else
  fail "Tests failed. Fix src/useAuthGuard.ts."
fi
