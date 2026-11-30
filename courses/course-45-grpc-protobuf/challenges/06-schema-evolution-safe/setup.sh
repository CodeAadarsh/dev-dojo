#!/usr/bin/env bash
# Plants the "Schema Evolution: Safe vs Breaking" challenge.
# No Go compilation needed — the learner analyzes proto files and writes answers.
# Idempotent.
set -euo pipefail

SLUG="06-schema-evolution-safe"
BASE="$HOME/.kube-dojo-work/course-45"
WORK="$BASE/$SLUG"
mkdir -p "$WORK"

# ── v1 proto (old schema) ──────────────────────────────────────────────────────
cat > "$WORK/catalog_v1.proto" << 'EOF'
syntax = "proto3";
package catalog.v1;
option go_package = "example.com/catalog/v1;catalogv1";

// ProductService manages the product catalog.
service ProductService {
  rpc GetProduct(GetProductRequest) returns (Product);
  rpc ListProducts(ListProductsRequest) returns (ListProductsResponse);
}

message Product {
  string id = 1;
  string name = 2;
  int32 price_cents = 3;
  string category = 4;
  bool in_stock = 5;
  repeated string tags = 6;
  ProductStatus status = 7;
  string sku = 8;
}

enum ProductStatus {
  PRODUCT_STATUS_UNSPECIFIED = 0;
  PRODUCT_STATUS_ACTIVE = 1;
  PRODUCT_STATUS_DISCONTINUED = 2;
  PRODUCT_STATUS_DRAFT = 3;
}

message GetProductRequest {
  string id = 1;
}

message ListProductsRequest {
  string category = 1;
  int32 page_size = 2;
  string page_token = 3;
}

message ListProductsResponse {
  repeated Product products = 1;
  string next_page_token = 2;
}
EOF

# ── proposed v2 proto with 6 candidate changes ────────────────────────────────
cat > "$WORK/catalog_v2_proposed.proto" << 'EOF'
syntax = "proto3";
package catalog.v1;   // package unchanged — same package
option go_package = "example.com/catalog/v1;catalogv1";

// ProductService manages the product catalog.
// CHANGE A: Added a new RPC CreateProduct — this is an ADDITION.
service ProductService {
  rpc GetProduct(GetProductRequest) returns (Product);
  rpc ListProducts(ListProductsRequest) returns (ListProductsResponse);
  rpc CreateProduct(CreateProductRequest) returns (Product);  // NEW
}

message Product {
  string id = 1;
  string name = 2;
  // CHANGE B: price_cents (int32) renamed to price_usd (int64), SAME field number 3.
  //           Both the name AND the type changed.
  int64 price_usd = 3;
  string category = 4;
  bool in_stock = 5;
  repeated string tags = 6;
  ProductStatus status = 7;
  // CHANGE C: sku field (number 8) removed. No "reserved 8" added.
  // sku = 8 is GONE with no reserved statement.

  // CHANGE D: New field added with a new field number.
  string description = 9;

  // CHANGE E: weight_grams added — but it reuses field number 8 (the old sku's slot).
  // Note: sku was at field 8. weight_grams is now also at field 8.
  int32 weight_grams = 8;
}

enum ProductStatus {
  PRODUCT_STATUS_UNSPECIFIED = 0;
  PRODUCT_STATUS_ACTIVE = 1;
  PRODUCT_STATUS_DISCONTINUED = 2;
  // CHANGE F: PRODUCT_STATUS_DRAFT (value 3) removed. No "reserved 3" in the enum.
  // The value 3 no longer exists in the enum.
}

message GetProductRequest {
  string id = 1;
}

message ListProductsRequest {
  string category = 1;
  int32 page_size = 2;
  string page_token = 3;
}

message ListProductsResponse {
  repeated Product products = 1;
  string next_page_token = 2;
}

// New request message for CreateProduct (accompanies CHANGE A)
message CreateProductRequest {
  Product product = 1;
}
EOF

# ── Rubric / question file for the learner ─────────────────────────────────────
cat > "$WORK/rubric.md" << 'EOF'
# Schema Evolution Quiz

Compare catalog_v1.proto and catalog_v2_proposed.proto.
Six candidate changes are labelled A through F.

Your task: identify EXACTLY which 3 changes are BREAKING.

A change is BREAKING if an old-compiled client talking to a new server
(or a new client talking to an old server) would receive incorrect data,
a panic, or an error — not just a "harmless unknown field" situation.

## The Six Changes

A: Added new RPC CreateProduct to ProductService
B: price_cents (int32, field 3) renamed to price_usd AND changed to int64 (field 3)
C: sku field (field 8) removed — no "reserved 8" added
D: New field description added at field number 9
E: New field weight_grams added at field number 8 (the old sku field number)
F: PRODUCT_STATUS_DRAFT enum value (number 3) removed — no "reserved 3"

## Your Answer

Edit answers.txt and write exactly 3 of the letters A-F, one per line.
Example format (not the answer):
  A
  C
  E

Then run verify.sh to check.
EOF

# ── Starter answers.txt ────────────────────────────────────────────────────────
cat > "$WORK/answers.txt" << 'EOF'
# Replace the three X placeholders below with the letters of the breaking changes.
# One letter per line. Exactly 3 answers. Do not include the '#' lines.
X
X
X
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Files planted:"
echo "  catalog_v1.proto          — the original schema"
echo "  catalog_v2_proposed.proto — the proposed changes (A through F labelled)"
echo "  rubric.md                 — explanation of each change"
echo "  answers.txt               — fill in your 3 answers here"
echo ""
echo "Mission: identify the 3 BREAKING changes (A-F) and write them in answers.txt"
echo ""
echo "Verify: bash courses/course-45-grpc-protobuf/challenges/06-schema-evolution-safe/verify.sh"
