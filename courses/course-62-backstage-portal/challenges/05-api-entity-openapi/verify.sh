#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/05-api-entity-openapi"
API_FILE="$WORK_DIR/api-entity.yaml"
COMP_FILE="$WORK_DIR/component.yaml"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: API Entity with OpenAPI Spec"

[ -f "$API_FILE" ] || fail "api-entity.yaml not found at $API_FILE — create it first"
[ -f "$COMP_FILE" ] || fail "component.yaml not found — run setup.sh to restore it"

# --- API entity checks ---

grep -q "apiVersion: backstage.io/v1" "$API_FILE" || fail "api-entity.yaml must have apiVersion: backstage.io/v1alpha1 or v1beta1"
grep -q "^kind: API" "$API_FILE" || fail "api-entity.yaml kind must be 'API'"
grep -q "name: inventory-api" "$API_FILE" || fail "API entity metadata.name must be 'inventory-api'"
grep -q "namespace: default" "$API_FILE" || fail "API entity metadata.namespace must be 'default'"

# spec checks
grep -q "type: openapi" "$API_FILE" || fail "API entity spec.type must be 'openapi'"
grep -q "lifecycle:" "$API_FILE" || fail "API entity spec.lifecycle is missing"
grep -qE "lifecycle:\s*(experimental|production|deprecated)" "$API_FILE" || fail "spec.lifecycle must be experimental, production, or deprecated"
grep -q "owner:" "$API_FILE" || fail "API entity spec.owner is missing"
grep -qE "owner:\s+[a-z]+:[a-z]" "$API_FILE" || fail "spec.owner must be a fully-qualified entity reference (kind:namespace/name)"
grep -q "definition:" "$API_FILE" || fail "API entity spec.definition is missing — use \$text: ./openapi.yaml or inline the spec"

# --- Component entity checks ---

grep -q "name: inventory-service" "$COMP_FILE" || fail "component.yaml must still have name: inventory-service"
grep -q "providesApis:" "$COMP_FILE" || fail "component.yaml spec.providesApis is missing — add the link to the API entity"
grep -q "inventory-api" "$COMP_FILE" || fail "spec.providesApis must reference 'inventory-api'"

# The reference should be fully qualified
grep -qE "(api:default/inventory-api|- inventory-api)" "$COMP_FILE" || \
  fail "spec.providesApis should use 'api:default/inventory-api' as the reference"

echo ""
echo "==> All checks passed. API entity created and Component linked correctly."
echo ""
echo 'KUBE{api_entity_openapi_linked_to_component}'
