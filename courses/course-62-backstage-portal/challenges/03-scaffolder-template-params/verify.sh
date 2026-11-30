#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/03-scaffolder-template-params"
FILE="$WORK_DIR/template.yaml"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Scaffolder Template Parameters"

[ -f "$FILE" ] || fail "template.yaml not found at $FILE — run setup.sh first"

# 1. apiVersion must be preserved
grep -q "apiVersion: scaffolder.backstage.io/v1beta3" "$FILE" || fail "apiVersion must remain scaffolder.backstage.io/v1beta3"

# 2. kind must be Template
grep -q "^kind: Template" "$FILE" || fail "kind must remain Template"

# 3. name field must use type: string (not type: text)
# Check there is a 'type: string' near the name field — verify no 'type: text' remains
grep -q "type: text" "$FILE" && fail "Invalid JSON Schema type 'text' found — JSON Schema uses 'string', not 'text'" || true

# 4. No 'type: group' anywhere
grep -q "type: group" "$FILE" && fail "Invalid JSON Schema type 'group' found — use 'string' with ui:field: OwnerPicker for group/user pickers" || true

# 5. repoUrl must use ui:field: RepoUrlPicker (not RepoPicker)
grep -q "RepoPicker" "$FILE" && fail "Invalid ui:field 'RepoPicker' — the correct field name is 'RepoUrlPicker'" || true
grep -q "RepoUrlPicker" "$FILE" || fail "repoUrl field must use 'ui:field: RepoUrlPicker'"

# 6. schedule field must have a type
# Check the schedule property has a type key — look for 'schedule:' block followed by 'type:'
# We do this by checking the yaml has 'type:' in the properties section
# A simple check: schedule must have type: string in the file
grep -q "schedule:" "$FILE" || fail "schedule field was removed — it must remain in the parameters"
# Count occurrences of type: string — should be at least 3 (name, owner, schedule)
TYPE_STRING_COUNT=$(grep -c "type: string" "$FILE" || true)
[ "$TYPE_STRING_COUNT" -ge 3 ] || fail "schedule field is missing 'type: string' — all JSON Schema properties need a type"

# 7. required must be an array (contains square brackets or multi-line list)
grep -q "required:" "$FILE" || fail "required field is missing"
# Check it is NOT a bare string (the broken form had required: "name")
grep -qE 'required:\s*"' "$FILE" && fail "required must be a YAML array, not a bare string — use required: [name, repoUrl, owner] or multi-line list format" || true

# 8. required must contain name, repoUrl, and owner
grep -qE "(- name|name,|\[name)" "$FILE" || fail "required array must include 'name'"
grep -qE "(- repoUrl|repoUrl,|repoUrl\])" "$FILE" || fail "required array must include 'repoUrl'"
grep -qE "(- owner|owner,|owner\])" "$FILE" || fail "required array must include 'owner'"

echo ""
echo "==> All checks passed. Template parameters are structurally valid."
echo ""
echo 'KUBE{template_params_schema_fixed}'
