#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/sre-interview/04-capacity-envelope-math"
PLAN="$WORK_DIR/capacity_plan.md"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Verifying: Capacity Envelope Math"

[ -d "$WORK_DIR" ] || fail "Work directory not found — run setup.sh first"
[ -f "$PLAN" ] || fail "capacity_plan.md not found at $PLAN"
pass "capacity_plan.md exists"

grep -q "## Daily Event Volume" "$PLAN" || \
  fail "Required section '## Daily Event Volume' not found in capacity_plan.md"
pass "Section: Daily Event Volume present"

grep -q "## Raw Storage" "$PLAN" || \
  fail "Required section '## Raw Storage (90 days)' not found in capacity_plan.md"
pass "Section: Raw Storage present"

grep -q "## Compressed Storage" "$PLAN" || \
  fail "Required section '## Compressed Storage' not found in capacity_plan.md"
pass "Section: Compressed Storage present"

grep -q "## Replicated Storage" "$PLAN" || \
  fail "Required section '## Replicated Storage' not found in capacity_plan.md"
pass "Section: Replicated Storage present"

grep -q "## Total With Headroom" "$PLAN" || \
  fail "Required section '## Total With Headroom' not found in capacity_plan.md"
pass "Section: Total With Headroom present"

grep -q "135 TB" "$PLAN" || \
  fail "Final answer '135 TB' not found in capacity_plan.md — check your math"
pass "Final answer 135 TB present"

echo ""
echo "==> Capacity plan correct. All sections present, 135 TB verified."
echo ""
printf '%s' 'KUBE{capacity_total_storage_135_tb}'
echo ""
