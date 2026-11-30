#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/08-system-entity-dependency"
SYSTEM_FILE="$WORK_DIR/system.yaml"
CART_FILE="$WORK_DIR/cart-service.yaml"
CHECKOUT_FILE="$WORK_DIR/checkout-service.yaml"
PAYMENT_FILE="$WORK_DIR/payment-gateway.yaml"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: System Entity and Service Dependencies"

[ -f "$SYSTEM_FILE" ] || fail "system.yaml not found — create it first"
[ -f "$CART_FILE" ] || fail "cart-service.yaml not found — run setup.sh to restore it"
[ -f "$CHECKOUT_FILE" ] || fail "checkout-service.yaml not found — run setup.sh to restore it"
[ -f "$PAYMENT_FILE" ] || fail "payment-gateway.yaml not found — run setup.sh to restore it"

# --- System entity checks ---

grep -q "apiVersion: backstage.io/v1" "$SYSTEM_FILE" || fail "system.yaml must have valid apiVersion (backstage.io/v1alpha1 or v1beta1)"
grep -q "^kind: System" "$SYSTEM_FILE" || fail "system.yaml kind must be 'System'"
grep -q "name: checkout-platform" "$SYSTEM_FILE" || fail "System metadata.name must be 'checkout-platform'"
grep -q "namespace: default" "$SYSTEM_FILE" || fail "System metadata.namespace must be 'default'"
grep -q "owner:" "$SYSTEM_FILE" || fail "System entity spec.owner is missing"
grep -qE "owner:\s+[a-z]+:[a-z]" "$SYSTEM_FILE" || fail "System spec.owner must be a fully-qualified entity reference (kind:namespace/name)"
grep -q "checkout-team" "$SYSTEM_FILE" || fail "System spec.owner should reference checkout-team"

# --- cart-service checks ---

grep -q "name: cart-service" "$CART_FILE" || fail "cart-service.yaml name must remain 'cart-service'"
grep -q "system:" "$CART_FILE" || fail "cart-service.yaml is missing spec.system"
grep -q "checkout-platform" "$CART_FILE" || fail "cart-service.yaml spec.system must reference 'checkout-platform'"

# --- checkout-service checks ---

grep -q "name: checkout-service" "$CHECKOUT_FILE" || fail "checkout-service.yaml name must remain 'checkout-service'"
grep -q "system:" "$CHECKOUT_FILE" || fail "checkout-service.yaml is missing spec.system"
grep -q "checkout-platform" "$CHECKOUT_FILE" || fail "checkout-service.yaml spec.system must reference 'checkout-platform'"

# --- payment-gateway checks ---

grep -q "name: payment-gateway" "$PAYMENT_FILE" || fail "payment-gateway.yaml name must remain 'payment-gateway'"
grep -q "system:" "$PAYMENT_FILE" || fail "payment-gateway.yaml is missing spec.system"
grep -q "checkout-platform" "$PAYMENT_FILE" || fail "payment-gateway.yaml spec.system must reference 'checkout-platform'"

# All three components reference the same system
CART_SYS=$(grep "system:" "$CART_FILE" | tr -d ' ' | sed 's/system://')
CHECKOUT_SYS=$(grep "system:" "$CHECKOUT_FILE" | tr -d ' ' | sed 's/system://')
PAYMENT_SYS=$(grep "system:" "$PAYMENT_FILE" | tr -d ' ' | sed 's/system://')

[ "$CART_SYS" = "$CHECKOUT_SYS" ] || fail "All three services must reference the same system — cart and checkout differ"
[ "$CART_SYS" = "$PAYMENT_SYS" ] || fail "All three services must reference the same system — cart and payment-gateway differ"

echo ""
echo "==> All checks passed. System entity created and all 3 services linked."
echo ""
echo 'KUBE{system_entity_groups_services}'
