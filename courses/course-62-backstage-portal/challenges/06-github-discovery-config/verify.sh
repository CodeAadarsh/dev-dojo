#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/06-github-discovery-config"
CONFIG="$WORK_DIR/app-config.yaml"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: GitHub Discovery Provider Config"

[ -f "$CONFIG" ] || fail "app-config.yaml not found at $CONFIG — run setup.sh first"

# 1. Static locations must still be present
grep -q "catalog:" "$CONFIG" || fail "catalog: section is missing"
grep -q "locations:" "$CONFIG" || fail "catalog.locations section was removed — do not remove existing locations"
grep -q "entities.yaml" "$CONFIG" || fail "catalog.locations must still contain the examples/entities.yaml entry"

# 2. providers section must exist
grep -q "providers:" "$CONFIG" || fail "catalog.providers section is missing — add it under catalog:"

# 3. github discovery provider must exist
grep -q "github:" "$CONFIG" || fail "catalog.providers.github section is missing"

# 4. provider key must be my-org
grep -q "my-org:" "$CONFIG" || fail "provider key must be 'my-org:' (found under catalog.providers.github)"

# 5. organization must be my-engineering-org
grep -q "organization:" "$CONFIG" || fail "github provider is missing 'organization:' field"
grep -q "my-engineering-org" "$CONFIG" || fail "organization must be 'my-engineering-org' exactly"

# 6. catalogPath
grep -q "catalogPath:" "$CONFIG" || fail "github provider is missing 'catalogPath:' field"
grep -q "/catalog-info.yaml" "$CONFIG" || fail "catalogPath must be '/catalog-info.yaml'"

# 7. filters section
grep -q "filters:" "$CONFIG" || fail "github provider is missing 'filters:' section"
grep -q "branch:" "$CONFIG" || fail "filters must include 'branch:' field"
grep -q "main" "$CONFIG" || fail "filters.branch must be 'main'"

# 8. schedule section
grep -q "schedule:" "$CONFIG" || fail "github provider is missing 'schedule:' section"
grep -q "frequency:" "$CONFIG" || fail "schedule is missing 'frequency:' field"
grep -q "timeout:" "$CONFIG" || fail "schedule is missing 'timeout:' field"

# 9. integrations must still be present
grep -q "integrations:" "$CONFIG" || fail "integrations: section was removed — do not remove it"
grep -q "github.com" "$CONFIG" || fail "integrations.github must still be present"

echo ""
echo "==> All checks passed. GitHub discovery provider is correctly configured."
echo ""
echo 'KUBE{github_discovery_provider_configured}'
