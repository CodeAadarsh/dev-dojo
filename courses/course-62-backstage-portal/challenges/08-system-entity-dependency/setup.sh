#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/08-system-entity-dependency"
mkdir -p "$WORK_DIR"

echo "==> Setting up: System Entity and Service Dependencies"

cat > "$WORK_DIR/cart-service.yaml" << 'YAML'
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: cart-service
  namespace: default
  description: "Shopping cart management — add, remove, calculate totals"
  annotations:
    github.com/project-slug: my-org/cart-service
    backstage.io/techdocs-ref: dir:.
  tags:
    - go
    - grpc
spec:
  type: service
  lifecycle: production
  owner: group:default/checkout-team
YAML

cat > "$WORK_DIR/checkout-service.yaml" << 'YAML'
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: checkout-service
  namespace: default
  description: "Orchestrates the checkout flow — validates cart, applies coupons, initiates payment"
  annotations:
    github.com/project-slug: my-org/checkout-service
    backstage.io/techdocs-ref: dir:.
  tags:
    - go
    - rest
spec:
  type: service
  lifecycle: production
  owner: group:default/checkout-team
  dependsOn:
    - component:default/cart-service
    - component:default/payment-gateway
YAML

cat > "$WORK_DIR/payment-gateway.yaml" << 'YAML'
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: payment-gateway
  namespace: default
  description: "Routes payments to Stripe, Razorpay, and UPI processors"
  annotations:
    github.com/project-slug: my-org/payment-gateway
    backstage.io/techdocs-ref: dir:.
  tags:
    - go
    - grpc
    - payments
spec:
  type: service
  lifecycle: production
  owner: group:default/checkout-team
YAML

# Remove system.yaml so the learner creates it
rm -f "$WORK_DIR/system.yaml"

echo ""
echo "==> Setup complete."
echo ""
echo "    Work directory: $WORK_DIR"
echo ""
echo "    Files present:"
echo "    - cart-service.yaml      (no spec.system)"
echo "    - checkout-service.yaml  (no spec.system)"
echo "    - payment-gateway.yaml   (no spec.system)"
echo ""
echo "    You need to:"
echo "    1. Create system.yaml (the System entity for checkout-platform)"
echo "    2. Add spec.system: system:default/checkout-platform to all 3 component files"
echo ""
echo "    Then run: bash verify.sh"
