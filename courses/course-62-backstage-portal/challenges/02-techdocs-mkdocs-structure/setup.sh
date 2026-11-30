#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/02-techdocs-mkdocs-structure"
mkdir -p "$WORK_DIR/docs"

echo "==> Setting up: TechDocs MkDocs Structure"

# Create placeholder docs files (architecture.md already there, index.md missing)
cat > "$WORK_DIR/docs/architecture.md" << 'MD'
# Architecture

The notification service uses a fan-out pattern:

- Accepts notification requests via gRPC
- Routes to email, SMS, or push notification providers
- Stores delivery receipts in PostgreSQL
MD

# Remove mkdocs.yml if it exists so the learner has to create it fresh
rm -f "$WORK_DIR/mkdocs.yml"

# Remove index.md so the learner has to create it
rm -f "$WORK_DIR/docs/index.md"

echo ""
echo "==> Setup complete."
echo ""
echo "    Work directory: $WORK_DIR"
echo ""
echo "    You need to create:"
echo "    1. mkdocs.yml   — MkDocs config with techdocs-core plugin"
echo "    2. docs/index.md — homepage (must have a # heading)"
echo ""
echo "    Then run: bash verify.sh"
