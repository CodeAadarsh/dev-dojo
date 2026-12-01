#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/05-api-entity-openapi"
mkdir -p "$WORK_DIR"

echo "==> Setting up: API Entity with OpenAPI Spec"

# Component entity — has no providesApis yet
cat > "$WORK_DIR/component.yaml" << 'YAML'
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: inventory-service
  namespace: default
  description: "Tracks product inventory across all warehouses"
  annotations:
    github.com/project-slug: my-org/inventory-service
    backstage.io/techdocs-ref: dir:.
  tags:
    - go
    - rest
spec:
  type: service
  lifecycle: production
  owner: group:default/inventory-team
  system: system:default/inventory-platform
YAML

# Minimal OpenAPI stub (the $text placeholder would inline this)
cat > "$WORK_DIR/openapi.yaml" << 'YAML'
openapi: "3.0.3"
info:
  title: Inventory API
  description: REST API for inventory management
  version: "2.0.0"
servers:
  - url: https://inventory.example.com/v2
paths:
  /items:
    get:
      summary: List inventory items
      operationId: listItems
      parameters:
        - name: warehouseId
          in: query
          schema:
            type: string
      responses:
        "200":
          description: List of items
          content:
            application/json:
              schema:
                type: array
                items:
                  $ref: '#/components/schemas/Item'
  /items/{id}:
    get:
      summary: Get a single inventory item
      operationId: getItem
      parameters:
        - name: id
          in: path
          required: true
          schema:
            type: string
      responses:
        "200":
          description: Item details
          content:
            application/json:
              schema:
                $ref: '#/components/schemas/Item'
        "404":
          description: Item not found
components:
  schemas:
    Item:
      type: object
      required: [id, sku, quantity]
      properties:
        id:
          type: string
        sku:
          type: string
        quantity:
          type: integer
        warehouseId:
          type: string
YAML

# Remove api-entity.yaml if it exists so learner creates it fresh
rm -f "$WORK_DIR/api-entity.yaml"

echo ""
echo "==> Setup complete."
echo ""
echo "    Work directory: $WORK_DIR"
echo ""
echo "    Files present:"
echo "    - component.yaml  (Component entity — needs providesApis added)"
echo "    - openapi.yaml    (OpenAPI spec stub — already there)"
echo ""
echo "    You need to:"
echo "    1. Create api-entity.yaml (the API entity)"
echo "    2. Edit component.yaml to add spec.providesApis"
echo ""
echo "    Then run: bash verify.sh"
