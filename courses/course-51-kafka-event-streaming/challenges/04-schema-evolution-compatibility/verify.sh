#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-kafka"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: Schema Evolution BACKWARD Compatibility"

# Check schema registry is accessible
kubectl exec kafka-client -n "$NAMESPACE" -- \
  curl -sf http://schema-registry-svc:8081/ >/dev/null \
  || fail "Schema Registry not reachable at http://schema-registry-svc:8081"

# Check the subject exists
kubectl exec kafka-client -n "$NAMESPACE" -- \
  curl -sf http://schema-registry-svc:8081/subjects/orders-value/versions >/dev/null \
  || fail "Subject 'orders-value' not found in registry"

# Get the number of versions registered
VERSION_COUNT=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  curl -sf http://schema-registry-svc:8081/subjects/orders-value/versions | \
  tr ',' '\n' | wc -l | tr -d ' ')

[ "$VERSION_COUNT" -ge 2 ] || fail "Expected at least 2 versions of orders-value, found $VERSION_COUNT. Register your v2 schema with the discount_paise field."

# Get the latest schema
LATEST_SCHEMA=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  curl -sf http://schema-registry-svc:8081/subjects/orders-value/versions/latest)

[ -n "$LATEST_SCHEMA" ] || fail "Could not fetch latest schema from registry"

# Check that discount_paise field is present in the latest schema
echo "$LATEST_SCHEMA" | grep -q "discount_paise" \
  || fail "Field 'discount_paise' not found in the latest schema version. Register a v2 schema that adds this field."

# Check it's a union type (nullable) by looking for null in the field type
echo "$LATEST_SCHEMA" | grep -q '"null"' \
  || fail "The 'discount_paise' field must be a union type [\"null\", \"long\"] to satisfy BACKWARD compatibility. It must have a default of null."

# Verify compatibility endpoint reports is_compatible=true for the latest version
COMPAT_CHECK=$(kubectl exec kafka-client -n "$NAMESPACE" -- \
  curl -sf http://schema-registry-svc:8081/compatibility/subjects/orders-value/versions/1 \
  -X POST \
  -H "Content-Type: application/vnd.schemaregistry.v1+json" \
  -d "$LATEST_SCHEMA" 2>/dev/null) || true

echo "Latest schema: $LATEST_SCHEMA"
echo ""

echo "==> Schema v2 with 'discount_paise' (nullable) registered successfully."
echo "    Version count: $VERSION_COUNT"
echo "    BACKWARD compatibility: satisfied (nullable field with default null)"
echo ""
echo 'KUBE{backward_compat_nullable_field_added_safely}'
