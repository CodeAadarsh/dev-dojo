#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/01-catalog-entity-registration"
mkdir -p "$WORK_DIR"

echo "==> Setting up: Catalog Entity Registration"

# Write the broken catalog-info.yaml — idempotent overwrite
cat > "$WORK_DIR/catalog-info.yaml" << 'YAML'
# This catalog-info.yaml has 4 problems — find and fix all of them.
apiVersion: backstage.io/v2
kind: Microservice
metadata:
  name: order-service
  namespace: default
  description: "Manages customer orders and fulfillment"
  tags:
    - go
    - grpc
  annotations:
    github.com/project-slug: my-org/order-service
    backstage.io/techdocs-ref: dir:.
spec:
  type: service
  owner: platform-team
YAML

echo ""
echo "==> Setup complete."
echo ""
echo "    Broken catalog-info.yaml is at:"
echo "    $WORK_DIR/catalog-info.yaml"
echo ""
echo "    Find and fix the 4 problems, then run:"
echo "    bash verify.sh"
