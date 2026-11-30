#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/02-techdocs-mkdocs-structure"
MKDOCS="$WORK_DIR/mkdocs.yml"
INDEX="$WORK_DIR/docs/index.md"
ARCH="$WORK_DIR/docs/architecture.md"

fail() { echo "FAIL: $1" >&2; exit 1; }

echo "==> Verifying: TechDocs MkDocs Structure"

# Check mkdocs.yml exists
[ -f "$MKDOCS" ] || fail "mkdocs.yml not found at $MKDOCS — create it first"

# Check docs/index.md exists
[ -f "$INDEX" ] || fail "docs/index.md not found at $INDEX — create it first"

# Check docs/architecture.md still exists (must not have been deleted)
[ -f "$ARCH" ] || fail "docs/architecture.md was deleted — run setup.sh again to restore it"

# Check site_name is set to Notification Service
grep -q "site_name:" "$MKDOCS" || fail "mkdocs.yml is missing 'site_name:'"
grep -q "Notification Service" "$MKDOCS" || fail "site_name must be 'Notification Service'"

# Check docs_dir
grep -q "docs_dir:" "$MKDOCS" || fail "mkdocs.yml is missing 'docs_dir:'"
grep -q "docs_dir: docs" "$MKDOCS" || fail "docs_dir must be 'docs'"

# Check theme.name is material
grep -q "name: material" "$MKDOCS" || fail "theme.name must be 'material' — techdocs-core requires the Material theme"

# Check plugins contains techdocs-core
grep -q "plugins:" "$MKDOCS" || fail "mkdocs.yml is missing 'plugins:' section"
grep -q "techdocs-core" "$MKDOCS" || fail "plugins must include 'techdocs-core' — this is required for Backstage TechDocs rendering"

# Check nav exists with required entries
grep -q "^nav:" "$MKDOCS" || fail "mkdocs.yml is missing 'nav:' section"
grep -q "index.md" "$MKDOCS" || fail "nav must include an entry pointing to index.md"
grep -q "architecture.md" "$MKDOCS" || fail "nav must include an entry pointing to architecture.md"

# Check docs/index.md has a top-level heading
grep -q "^# " "$INDEX" || fail "docs/index.md must start with a top-level Markdown heading (# Your Title)"

echo ""
echo "==> All checks passed. TechDocs structure is valid."
echo ""
echo 'KUBE{mkdocs_techdocs_structure_valid}'
