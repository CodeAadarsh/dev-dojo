#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/01-catalog-entity-registration"
FILE="$WORK_DIR/catalog-info.yaml"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Catalog Entity Registration"

[ -f "$FILE" ] || fail "catalog-info.yaml not found at $FILE — run setup.sh first"

# 1. apiVersion must be backstage.io/v1alpha1 or backstage.io/v1beta1
grep -q "apiVersion:" "$FILE" || fail "Missing apiVersion field"
grep -q "backstage.io/v1" "$FILE" || fail "apiVersion must be backstage.io/v1alpha1 or backstage.io/v1beta1 — not v2 or any other version"

# 2. kind must be Component (not Microservice or any other invalid kind)
grep -q "^kind:" "$FILE" || fail "Missing kind field"
grep -q "^kind: Component" "$FILE" || fail "kind must be 'Component' — 'Microservice' is not a valid Backstage entity kind"

# 3. metadata.name must still be order-service
grep -q "name: order-service" "$FILE" || fail "metadata.name must remain 'order-service'"

# 4. spec.lifecycle must be present
grep -q "lifecycle:" "$FILE" || fail "spec.lifecycle is missing — Component entities require lifecycle (experimental/production/deprecated)"

# 5. spec.lifecycle must have a valid value
grep -qE "lifecycle:\s*(experimental|production|deprecated)" "$FILE" || fail "spec.lifecycle must be one of: experimental, production, deprecated"

# 6. spec.owner must be a fully-qualified entity reference (kind:namespace/name)
grep -q "owner:" "$FILE" || fail "spec.owner is missing"
grep -qE "owner:\s+[a-z]+:[a-z]" "$FILE" || fail "spec.owner must be a fully-qualified entity reference like 'group:default/platform-team' — bare names like 'platform-team' are invalid"

echo ""
echo "==> All checks passed. catalog-info.yaml is structurally valid."
echo ""
echo 'KUBE{catalog_entity_kind_component_registered}'
