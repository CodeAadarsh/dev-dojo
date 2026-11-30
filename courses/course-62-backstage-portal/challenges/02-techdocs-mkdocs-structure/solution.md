# TechDocs MkDocs Structure — Solution

## Creating mkdocs.yml

```yaml
site_name: Notification Service
site_description: Documentation for the Notification Service

docs_dir: docs

theme:
  name: material

plugins:
  - techdocs-core

nav:
  - Home: index.md
  - Architecture: architecture.md
```

## Creating docs/index.md

```markdown
# Notification Service

Fan-out notification delivery service supporting email, SMS, and push notifications.

## Overview

The notification service accepts requests via gRPC and routes them to the appropriate
delivery provider based on notification type and user preferences.

## Quick Start

See the [Architecture](architecture.md) page for the system design.
```

## Why techdocs-core is Required

The `techdocs-core` MkDocs plugin is a pip package (`mkdocs-techdocs-core`) that:

1. Activates the Material theme (required by Backstage's TechDocs renderer)
2. Enables Mermaid diagram support
3. Adds code copy buttons
4. Integrates search with Backstage's search system

Without it in `plugins:`, MkDocs builds succeed but the resulting site lacks Backstage styling and features.

## Verification

```bash
bash verify.sh
```

Expected output:
```
==> Verifying: TechDocs MkDocs Structure

==> All checks passed. TechDocs structure is valid.

KUBE{mkdocs_techdocs_structure_valid}
```

**Flag: `KUBE{mkdocs_techdocs_structure_valid}`**
