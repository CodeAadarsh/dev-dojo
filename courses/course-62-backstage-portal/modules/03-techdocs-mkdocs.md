# TechDocs & MkDocs — Documentation as Code in Backstage

> **Module 03 · Course 62** — TechDocs makes documentation a first-class citizen of your software catalog. Instead of a separate wiki that drifts out of sync with the code, docs live in the same repo as the service, are written in Markdown, versioned with Git, and rendered inside Backstage alongside the catalog entity. This module covers the full TechDocs stack: MkDocs configuration, the docs-as-code convention, the TechDocs builder, publishing to external storage, and the techdocs-core plugin.

---

## What TechDocs Is

TechDocs is the docs system built into Backstage. It:

1. Reads Markdown files from your Git repository
2. Renders them using MkDocs (a Python static site generator)
3. Publishes the generated HTML+assets to storage (local filesystem, S3, GCS, Azure Blob)
4. Serves them inside the Backstage frontend alongside the catalog entity

The key insight: docs are colocated with code. When code changes, docs change in the same PR. No separate wiki, no separate deploy step, no access control drift.

---

## Repository Layout — The Docs Convention

```
my-service/
├── catalog-info.yaml          # Points to docs via annotation
├── mkdocs.yml                 # MkDocs configuration
├── docs/
│   ├── index.md               # Required: the homepage
│   ├── architecture.md
│   ├── runbooks/
│   │   ├── deployment.md
│   │   └── rollback.md
│   └── api/
│       └── endpoints.md
```

The `catalog-info.yaml` annotation:

```yaml
metadata:
  annotations:
    backstage.io/techdocs-ref: dir:.
```

`dir:.` means "build TechDocs from the root of this repository (where `mkdocs.yml` is)." Alternatives:

- `dir:./docs` — if `mkdocs.yml` is in a subdirectory
- `url:https://github.com/my-org/my-repo/tree/main` — explicitly point to a specific URL

---

## mkdocs.yml — Full Reference

A minimal `mkdocs.yml`:

```yaml
site_name: My Service
site_description: Documentation for My Service

docs_dir: docs
theme:
  name: material           # techdocs-core requires 'material'

plugins:
  - techdocs-core          # required plugin — adds TechDocs features

nav:
  - Overview: index.md
  - Architecture: architecture.md
  - Runbooks:
    - Deployment: runbooks/deployment.md
    - Rollback: runbooks/rollback.md
  - API:
    - Endpoints: api/endpoints.md
```

A production-grade `mkdocs.yml` with extensions:

```yaml
site_name: Payment Service
site_description: "Payment processing service documentation"
site_url: ""

docs_dir: docs

theme:
  name: material
  palette:
    - scheme: default
      primary: indigo
      accent: indigo
      toggle:
        icon: material/brightness-7
        name: Switch to dark mode
    - scheme: slate
      primary: indigo
      accent: indigo
      toggle:
        icon: material/brightness-4
        name: Switch to light mode
  features:
    - navigation.sections
    - navigation.expand
    - search.highlight
    - content.code.copy

plugins:
  - techdocs-core          # MUST be first
  - search

markdown_extensions:
  - admonition
  - pymdownx.details
  - pymdownx.superfences:
      custom_fences:
        - name: mermaid
          class: mermaid
          format: !!python/name:pymdownx.superfences.fence_code_format
  - pymdownx.tabbed:
      alternate_style: true
  - attr_list
  - md_in_html

nav:
  - Home: index.md
  - Architecture:
    - Overview: architecture/overview.md
    - Database Schema: architecture/database.md
  - Runbooks:
    - Deployment: runbooks/deployment.md
    - Rollback: runbooks/rollback.md
    - Incident Response: runbooks/incidents.md
  - API Reference: api/reference.md
  - Changelog: changelog.md
```

---

## docs/index.md — The Required Homepage

TechDocs requires `docs/index.md` to exist:

```markdown
# Payment Service

> Processes card and UPI payment transactions. Handles fraud detection, 
> retry logic, and settlement reporting.

## Quick Links

| Resource | Link |
|----------|------|
| GitHub | [my-org/payment-service](https://github.com/my-org/payment-service) |
| Grafana Dashboard | [Production Metrics](https://grafana.example.com/d/payments) |
| PagerDuty | [On-Call Schedule](https://my-org.pagerduty.com/service-directory/PABC123) |
| Runbook | [Deployment Guide](runbooks/deployment.md) |

## Overview

The payment service is a gRPC + REST service written in Go. It:

- Accepts payment requests from the checkout service
- Calls the fraud-detection API for risk scoring
- Processes transactions via the payment gateway integration
- Stores transaction records in PostgreSQL
- Publishes settlement events to Kafka

## SLOs

| SLI | Target | Current |
|-----|--------|---------|
| Availability | 99.9% | 99.95% |
| p99 latency | < 500ms | 230ms |
| Error rate | < 0.1% | 0.03% |
```

---

## TechDocs Builder: Local vs External

The TechDocs pipeline has two modes:

### local (development only)

Backstage generates the docs itself on every request using a Docker container or local `mkdocs` binary:

```yaml
# app-config.yaml
techdocs:
  builder: 'local'
  generator:
    runIn: 'docker'    # or 'local' if mkdocs is installed
  publisher:
    type: 'local'      # stores generated docs on the backend's local filesystem
```

This is fine for development but cannot scale — the backend restarts lose the generated docs, and multiple backend replicas fight over the filesystem.

### external (production)

A CI pipeline (GitHub Actions, etc.) runs `techdocs-cli generate` and `techdocs-cli publish` to push pre-built docs to cloud storage. Backstage reads directly from storage:

```yaml
# app-config.yaml (production)
techdocs:
  builder: 'external'  # tells Backstage NOT to build on request
  generator:
    runIn: 'docker'
  publisher:
    type: 'awsS3'       # or googleGcs, azureBlobStorage
    awsS3:
      bucketName: my-techdocs-bucket
      region: us-east-1
      # credentials from env or IAM role
```

GitHub Actions CI step:

```yaml
# .github/workflows/techdocs.yml
name: Publish TechDocs
on:
  push:
    branches: [main]
    paths: ['docs/**', 'mkdocs.yml']

jobs:
  publish-techdocs:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      
      - name: Setup Node.js
        uses: actions/setup-node@v4
        with:
          node-version: '20'
      
      - name: Install techdocs-cli
        run: npm install -g @techdocs/cli
      
      - name: Setup Python
        uses: actions/setup-python@v5
        with:
          python-version: '3.11'
      
      - name: Install MkDocs dependencies
        run: pip install mkdocs-techdocs-core
      
      - name: Generate TechDocs
        run: techdocs-cli generate --source-dir . --output-dir ./site --no-docker
      
      - name: Publish to S3
        run: |
          techdocs-cli publish \
            --publisher-type awsS3 \
            --storage-name my-techdocs-bucket \
            --entity default/component/payment-service \
            --directory ./site
        env:
          AWS_ACCESS_KEY_ID: ${{ secrets.AWS_ACCESS_KEY_ID }}
          AWS_SECRET_ACCESS_KEY: ${{ secrets.AWS_SECRET_ACCESS_KEY }}
          AWS_REGION: us-east-1
```

---

## techdocs-core Plugin

The `techdocs-core` MkDocs plugin is a Python package (`mkdocs-techdocs-core`) that extends MkDocs with features Backstage needs:

```bash
pip install mkdocs-techdocs-core
```

What it adds:
- **Material theme** — required base; TechDocs renders its custom theme on top
- **Mermaid diagrams** — `mermaid` fenced code blocks render as diagrams
- **Code highlighting** — Pygments-based syntax highlighting
- **Search** — integrated with Backstage's search
- **PlantUML** — if PlantUML server is configured
- **Admonitions** — `!!! note`, `!!! warning`, etc.

The `mkdocs.yml` must include `techdocs-core` in the plugins list:

```yaml
plugins:
  - techdocs-core    # always first
```

Do not add `mkdocs-material` separately — `techdocs-core` already bundles it. Adding it again causes version conflicts.

---

## Publishing Targets

### AWS S3

```yaml
techdocs:
  publisher:
    type: 'awsS3'
    awsS3:
      bucketName: ${TECHDOCS_S3_BUCKET}
      region: ${AWS_REGION}
      accountId: ${AWS_ACCOUNT_ID}  # optional, for cross-account
      # SSE encryption
      sse: 'aws:kms'
      sseKmsKeyId: ${KMS_KEY_ARN}
```

### Google Cloud Storage

```yaml
techdocs:
  publisher:
    type: 'googleGcs'
    googleGcs:
      bucketName: ${TECHDOCS_GCS_BUCKET}
      projectId: ${GCP_PROJECT_ID}
      # Uses application default credentials or:
      credentials: ${GCS_SERVICE_ACCOUNT_KEY}
```

### Azure Blob Storage

```yaml
techdocs:
  publisher:
    type: 'azureBlobStorage'
    azureBlobStorage:
      containerName: ${TECHDOCS_AZURE_CONTAINER}
      credentials:
        accountName: ${AZURE_STORAGE_ACCOUNT}
        accountKey: ${AZURE_STORAGE_KEY}
```

---

## Storage Layout

TechDocs stores generated docs with the entity reference as the path:

```
s3://my-techdocs-bucket/
  default/
    component/
      payment-service/
        index.html
        architecture/
          index.html
        assets/
          stylesheets/
            main.css
          images/
            arch-diagram.png
        techdocs_metadata.json
```

The `techdocs_metadata.json` file contains the build timestamp and entity reference — Backstage uses it to decide if regeneration is needed.

---

## Mermaid Diagrams in Docs

With `techdocs-core`, you get Mermaid support in Markdown:

````markdown
# Architecture

```mermaid
graph LR
    A[Checkout Service] -->|gRPC| B[Payment Service]
    B -->|REST| C[Fraud Detection API]
    B -->|SQL| D[(PostgreSQL)]
    B -->|Publish| E[Kafka]
    E -->|Subscribe| F[Settlement Service]
```
````

Sequence diagrams:

````markdown
```mermaid
sequenceDiagram
    participant C as Client
    participant P as Payment Service
    participant F as Fraud API
    participant DB as PostgreSQL

    C->>P: POST /v2/payments
    P->>F: GET /risk-score
    F-->>P: { score: 0.12 }
    P->>DB: INSERT INTO transactions
    DB-->>P: OK
    P-->>C: { status: "approved", id: "txn_123" }
```
````

---

## TechDocs Frontend — The techdocs Plugin

In `packages/app/src/App.tsx`:

```typescript
import {
  TechDocsIndexPage,
  TechDocsReaderPage,
} from '@backstage/plugin-techdocs';

// Add to routes
<Route path="/docs" element={<TechDocsIndexPage />} />
<Route
  path="/docs/:namespace/:kind/:name/*"
  element={<TechDocsReaderPage />}
/>
```

In `packages/app/src/components/catalog/EntityPage.tsx`:

```typescript
import { EntityTechdocsContent } from '@backstage/plugin-techdocs';
import { isTechDocsAvailable } from '@backstage/plugin-techdocs';

// Add a TechDocs tab to the entity page
const serviceEntityPage = (
  <EntityLayout>
    <EntityLayout.Route path="/" title="Overview">
      <OverviewPage />
    </EntityLayout.Route>
    <EntityLayout.Route
      path="/docs"
      title="Docs"
      if={isTechDocsAvailable}
    >
      <EntityTechdocsContent />
    </EntityLayout.Route>
  </EntityLayout>
);
```

---

## Add-On: techdocs-addon-mermaid

For richer diagram support, add the official Mermaid addon:

```bash
yarn add --cwd packages/app @backstage/plugin-techdocs-module-addons-contrib
```

```typescript
import { TechDocsAddons } from '@backstage/plugin-techdocs-react';
import { ReportIssue, Mermaid } from '@backstage/plugin-techdocs-module-addons-contrib';

<TechDocsReaderPage>
  <TechDocsAddons>
    <Mermaid config={{ theme: 'forest' }} />
    <ReportIssue />
  </TechDocsAddons>
</TechDocsReaderPage>
```

---

## Checkpoint

1. What does `backstage.io/techdocs-ref: dir:.` mean? What would `url:https://github.com/my-org/my-repo/tree/main` mean?
2. What is the difference between `builder: 'local'` and `builder: 'external'`? When would you use each?
3. What does the `mkdocs-techdocs-core` pip package add to a standard MkDocs installation?
4. What happens if you add `mkdocs-material` separately in addition to `techdocs-core` in `mkdocs.yml`?
5. Write the GitHub Actions CI step that generates and publishes TechDocs to S3.
6. What is the S3 path structure for a component `default/component/my-service`?
7. How does Backstage know whether to regenerate TechDocs or use the cached version?
8. What is `EntityTechdocsContent` and where do you add it?

➡ Next: **Scaffolder Templates** — automating the creation of new services with golden path templates.
