# Golden Paths & IDP — Templates, Maturity, and Measuring Adoption

> **Module 07 · Course 62** — An Internal Developer Platform is not a tool you deploy once and declare victory. It is a product: it has users, features, adoption metrics, and a roadmap. This module covers the golden path philosophy and how Backstage implements it via Software Templates, the IDP maturity model from CNCF's Platform Engineering Working Group, and practical approaches to measuring whether your portal is actually improving developer velocity.

---

## The Golden Path Philosophy

A golden path is an opinionated, well-maintained, low-friction route to doing a standard engineering task. The path is:

- **Opinionated** — it makes choices so the developer doesn't have to (which CI system, which logging library, which image base)
- **Well-maintained** — the platform team owns the scaffolding; when the library version changes, the template changes
- **Low-friction** — a developer can go from "I want to build a new service" to "I have a running skeleton with CI, TechDocs, and a catalog entry" in under 10 minutes

The alternative to a golden path is each team inventing their own scaffolding, which leads to N variations of CI configs, N variations of Dockerfile patterns, and no central place to roll out security fixes.

The golden path is not a mandate — it's the path of least resistance. Teams CAN deviate, but they own the consequences.

---

## Software Templates Library

A mature templates library covers the full range of common service types:

```
templates/
├── go-grpc-service/        # Go + gRPC + Prometheus + Helm
├── node-rest-api/          # Node.js + Express + OpenAPI
├── python-fastapi/         # Python + FastAPI + Poetry
├── react-microfrontend/    # React + Vite + Module Federation
├── data-pipeline/          # Python + Airflow + dbt
├── kafka-consumer/         # Go or Java Kafka consumer skeleton
├── infrastructure/
│   ├── aws-rds-postgres/   # Terraform module + catalog Resource entity
│   ├── s3-bucket/          # Terraform + IAM policy template
│   └── k8s-namespace/      # Kubernetes namespace + RBAC + NetworkPolicy
└── documentation-only/     # TechDocs-only component (for existing services)
```

Each template in this library is a first-class software entity — it has an owner (the platform team), a lifecycle (`production`), and its own TechDocs.

### Template Versioning Strategy

Templates evolve. When you update the Node.js skeleton from Express 4 to Express 5, services already created from the old template are not affected. That is intentional — the template is a scaffold, not a dependency. But you need to communicate:

1. **Template changelog** — keep a `CHANGELOG.md` in each template's skeleton. The first commit to a generated repo documents which template version was used.
2. **Migration guides** — when the template changes significantly, write a migration guide in TechDocs.
3. **Deprecation** — mark old templates with `lifecycle: deprecated` in their Template entity. The UI shows a deprecation warning before users proceed.

---

## Template Design Patterns

### The Two-Step Handoff

Best practice: separate "infrastructure" scaffolding from "application" scaffolding. Example flow:

**Step 1: Platform team scaffolds the infrastructure** (runs once)
- Creates GitHub repo with branch protection
- Creates Kubernetes namespace with NetworkPolicy, ResourceQuota, LimitRange
- Creates Grafana dashboard skeleton
- Creates PagerDuty service with escalation policy

**Step 2: Developer scaffolds their application** (runs for each new service)
- Clones application skeleton into the existing repo
- Registers the catalog entity
- Triggers the first CI run

This separation means infrastructure standards (team labels, namespace limits, alerting rules) are enforced once and not scattered across app-level templates.

### Linking Template Steps

```yaml
steps:
  - id: provision-infra
    name: Provision infrastructure via Terraform
    action: acme:terraform:apply
    input:
      module: github.com/my-org/platform-modules//kubernetes-namespace
      vars:
        name: ${{ parameters.name }}
        team: ${{ parameters.owner | parseEntityRef | pick('name') }}
        quota_cpu: "4"
        quota_memory: "8Gi"
  
  - id: fetch-app-skeleton
    name: Fetch application skeleton
    action: fetch:template
    input:
      url: ./skeleton
      values:
        name: ${{ parameters.name }}
        namespace: ${{ steps['provision-infra'].output.namespaceName }}
  
  - id: publish
    name: Publish repository
    action: publish:github
    input:
      repoUrl: ${{ parameters.repoUrl }}
  
  - id: register
    name: Register in catalog
    action: catalog:register
    input:
      repoContentsUrl: ${{ steps['publish'].output.repoContentsUrl }}
      catalogInfoPath: /catalog-info.yaml
```

### Input Validation with JSON Schema

Use JSON Schema to enforce input constraints:

```yaml
parameters:
  - title: Service Details
    properties:
      name:
        type: string
        pattern: '^[a-z][a-z0-9-]{2,30}[a-z0-9]$'
        description: Lowercase, hyphens only, 4-32 characters
      port:
        type: integer
        minimum: 1024
        maximum: 65535
        default: 8080
      replicas:
        type: integer
        enum: [1, 2, 3, 5, 8]
        description: Initial replica count (must be 1, 2, 3, 5, or 8)
      tier:
        type: string
        enum: [frontend, backend, data, infrastructure]
      features:
        type: array
        items:
          type: string
          enum: [grpc, kafka, redis, postgres]
        uniqueItems: true
```

---

## IDP Maturity Model

CNCF's Platform Engineering Working Group defines five maturity levels. Here is how they map to Backstage capabilities:

### Level 0: No Platform

- Each team has its own CI scripts, naming conventions, and deployment procedures.
- Onboarding a new service takes days.
- No central view of what services exist or who owns them.

### Level 1: Provisional Platform — Backstage up and running

Deliverables:
- Backstage deployed and accessible
- Core plugins: catalog, TechDocs, scaffolder, Kubernetes plugin
- GitHub organization connected (discovery provider)
- All existing services have `catalog-info.yaml` and appear in the catalog
- At least one golden path template for the most common service type

Metric: **Catalog coverage** = services with a catalog entity / total known services

### Level 2: Operationalized Platform — Reliability + ownership

Deliverables:
- Every service has an owner (non-broken `spec.owner`)
- Group hierarchy reflects the org chart
- SLO dashboards linked from each entity
- TechDocs coverage: > 50% of services have docs beyond the auto-generated stub
- Permission framework enabled, sensitive actions require authentication

Metric: **Orphan rate** = entities without valid owner / total entities. Target: < 5%.

### Level 3: Scalable Platform — Self-service + golden paths

Deliverables:
- Template library covers ≥ 3 service types (the most common ones in your org)
- New service from template to first deploy in < 15 minutes
- CI/CD patterns enforced via scaffolded Workflow files (not retrofitted)
- Security scanning wired into the CI template (image scanning, SAST, SBOM)
- Portal adoption: > 60% of developers use the portal monthly

Metric: **Template adoption** = services created via template / total new services in last quarter.

### Level 4: Optimizing Platform — Data-driven + developer feedback loop

Deliverables:
- Tech radar published and updated quarterly
- Deprecation workflow: template deprecation → migration guide → automated PR generation
- API entity coverage: every service with an API has an API entity with spec definition
- Developer portal NPS measured quarterly, action items tracked

Metric: **API definition coverage** = APIs with OpenAPI/GraphQL/proto spec in catalog / total APIs.

### Level 5: Advanced Platform — Platform as a product

Deliverables:
- Internal docs for the platform itself (how to use, how to contribute)
- Developer experience team owns the portal roadmap
- Metrics dashboards for platform engineers: entity staleness, TechDocs freshness, template usage by team
- Self-service infrastructure provisioning via templates (no manual steps)
- Portal contributes measurably to reduced onboarding time, reduced incident MTTR

Metric: **Onboarding time** = time from first commit to first deploy for a new service. Target: < 1 day.

---

## Measuring Portal Adoption

### Key Metrics

**1. Catalog Coverage**

```sql
SELECT
  COUNT(*) FILTER (WHERE kind = 'Component') AS total_components,
  COUNT(*) FILTER (WHERE kind = 'Component' AND spec->>'lifecycle' = 'production') AS prod_components,
  COUNT(*) FILTER (WHERE kind = 'Component' AND metadata->'annotations'->>'backstage.io/techdocs-ref' IS NOT NULL) AS with_techdocs
FROM entities;
```

**2. Orphaned Entity Rate**

Track via the Backstage catalog API:
```bash
# Count orphaned entities
curl -s "https://backstage.example.com/api/catalog/entities?filter=metadata.annotations.backstage.io/orphan=true" \
  | python3 -c "import sys,json; d=json.load(sys.stdin); print(len(d))"
```

**3. Template Usage**

Each scaffolder task run is logged. Build a Grafana dashboard from the scaffolder database:

```sql
SELECT
  spec->>'templateRef' AS template,
  DATE_TRUNC('week', created_at) AS week,
  COUNT(*) AS runs
FROM tasks
WHERE status = 'completed'
GROUP BY template, week
ORDER BY week DESC, runs DESC;
```

**4. TechDocs Freshness**

Compare the `techdocs_metadata.json` build timestamp against the latest commit in the entity's repo. Stale docs (> 30 days since code change) indicate a CI pipeline issue.

**5. Developer NPS (quarterly survey)**

Simple 1-question survey via Slack bot: "How likely are you to recommend the developer portal to a colleague? (0-10)". Track over time.

---

## Tech Radar

The Tech Radar plugin shows what technologies are recommended, in trial, on hold, or deprecated:

```typescript
// packages/app/src/lib/techRadarData.ts
import { TechRadarLoaderResponse, MovedState, RadarRing, RadarQuadrant, RadarEntry } from '@backstage/plugin-tech-radar';

export const techRadarData: TechRadarLoaderResponse = {
  quadrants: [
    { id: 'languages', name: 'Languages & Frameworks' },
    { id: 'platforms', name: 'Platforms' },
    { id: 'tools', name: 'Tools' },
    { id: 'techniques', name: 'Techniques' },
  ],
  rings: [
    { id: 'adopt', name: 'ADOPT', color: '#93c47d', description: 'Strongly recommended' },
    { id: 'trial', name: 'TRIAL', color: '#93d2d9', description: 'Worth pursuing' },
    { id: 'assess', name: 'ASSESS', color: '#fbdb84', description: 'Worth exploring' },
    { id: 'hold', name: 'HOLD', color: '#efafa9', description: 'Avoid new usage' },
  ],
  entries: [
    {
      id: 'go',
      title: 'Go',
      quadrant: 'languages',
      ring: 'adopt',
      description: 'Primary language for backend services',
      moved: MovedState.NoChange,
    },
    {
      id: 'grpc',
      title: 'gRPC',
      quadrant: 'techniques',
      ring: 'adopt',
      description: 'Standard inter-service communication protocol',
      moved: MovedState.NoChange,
    },
    {
      id: 'graphql',
      title: 'GraphQL',
      quadrant: 'techniques',
      ring: 'assess',
      description: 'Evaluate for BFF patterns; not recommended for service mesh',
      moved: MovedState.MovedIn,
    },
  ],
};
```

---

## Keeping the Portal Healthy

Governance without automation decays. Automate the golden path quality checks:

```yaml
# .github/workflows/catalog-lint.yml
name: Catalog Lint
on:
  pull_request:
    paths: ['**/catalog-info.yaml']

jobs:
  lint:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@v4
      - name: Validate catalog-info.yaml
        run: |
          npm install -g @backstage/cli
          backstage-cli catalog:validate --path . \
            --config ./validation-rules.yaml
```

Validation rules:

```yaml
# validation-rules.yaml
rules:
  - kind: Component
    required:
      - metadata.description       # no empty descriptions
      - spec.owner                  # owner required
      - metadata.annotations.backstage.io/techdocs-ref  # docs required
      - metadata.annotations.github.com/project-slug
    forbidden:
      - spec.owner: group:default/unknown  # catch placeholder owners
```

---

## Checkpoint

1. What is the difference between a golden path and a mandate? Why does the distinction matter for adoption?
2. What is the CNCF IDP Level 3 deliverable around time-to-first-deploy? How would you measure it?
3. What is the Tech Radar plugin and what does it communicate to developers?
4. Why should template versioning NOT work like library versioning (where you pin and upgrade)?
5. What metric best indicates whether the catalog is being kept current by teams?
6. Write the catalog entity for a Software Template that uses `lifecycle: deprecated` to signal engineers to avoid creating new services from it.
7. What does the Platform Engineering maturity model say about Level 5 ("Platform as a Product")? Name two concrete deliverables.
8. How would you measure TechDocs freshness programmatically?

---

## Course Summary

You've covered the full Backstage IDP stack:

| Module | Topic | Key Takeaway |
|--------|-------|--------------|
| 01 | Architecture | Frontend plugin system, backend plugin system, catalog ingestion pipeline, entity model |
| 02 | Software Catalog | catalog-info.yaml, processors, GitHub discovery, ownership model |
| 03 | TechDocs | MkDocs, builder modes, publishing to S3/GCS, techdocs-core |
| 04 | Scaffolder | Template entity, `${{ parameters }}`, built-in actions, custom actions |
| 05 | Plugins | Frontend (React + ApiRef), backend (Express + ExtensionPoint), proxy |
| 06 | RBAC & Auth | GitHub/OIDC sign-in, identity model, PermissionPolicy, catalog conditions |
| 07 | Golden Paths & IDP | Templates library, IDP maturity model, adoption metrics |

The challenges ahead will test your ability to apply these concepts hands-on: fixing broken entities, writing correct mkdocs configs, implementing custom actions, and enforcing ownership-based permissions.
