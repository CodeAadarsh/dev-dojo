#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/04-custom-scaffolder-action"
ACTION_FILE="$WORK_DIR/src/actions/writeConfig.js"
HARNESS_FILE="$WORK_DIR/src/test-harness.js"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Custom Scaffolder Action"

[ -f "$ACTION_FILE" ] || fail "writeConfig.js not found at $ACTION_FILE — run setup.sh first"
[ -f "$HARNESS_FILE" ] || fail "test-harness.js not found — run setup.sh to restore it"

# Check the test-harness.js has not been modified (we rely on its exit code)
# Simple sanity check: it must still reference createWriteConfigAction
grep -q "createWriteConfigAction" "$HARNESS_FILE" || fail "test-harness.js appears to have been modified — run setup.sh to restore it"

# Check the action file no longer has the unimplemented stub
grep -q "throw new Error('Action not implemented" "$ACTION_FILE" && \
  fail "writeConfig.js still has the unimplemented stub — complete the TODO sections"

# Check the action file has the correct action id
grep -q "acme:write-config" "$ACTION_FILE" || fail "Action id must be 'acme:write-config'"

# Check fs and path are used (the learner wrote file I/O)
grep -q "require('fs')" "$ACTION_FILE" || grep -q 'require("fs")' "$ACTION_FILE" || \
  fail "writeConfig.js must use the 'fs' module to write the config file"

# Run the actual test harness
echo ""
echo "==> Running test harness..."
echo ""
if node "$HARNESS_FILE"; then
  echo ""
  echo "==> All tests passed."
  echo ""
  echo 'KUBE{custom_scaffolder_action_implemented}'
else
  fail "Test harness failed — fix the failing tests and try again"
fi
