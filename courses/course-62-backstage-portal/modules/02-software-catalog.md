# Software Catalog Setup — catalog-info.yaml, Processors, Discovery

> **Module 02 · Course 62** — The catalog is only as good as the entities inside it. This module covers everything that feeds entities into the catalog: the `catalog-info.yaml` schema, entity processors that enrich and validate, location entities that act as pointers, the GitHub discovery provider that auto-registers repos at scale, and the ownership model that connects components to teams.

---

## catalog-info.yaml in Depth

Every entity is a YAML document following the Backstage entity schema. Multiple entities can live in one file, separated by `---`:

```yaml
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: payment-service
  namespace: default
  description: "Processes card and UPI payments"
  annotations:
    # Links Backstage to GitHub — used by PR/commit activity plugins
    github.com/project-slug: my-org/payment-service
    # Tells TechDocs where to find the docs — dir:. means same repo
    backstage.io/techdocs-ref: dir:.
    # Kubernetes plugin: which pods belong to this component
    backstage.io/kubernetes-id: payment-service
    # ArgoCD plugin: which app to show
    argocd/app-name: payment-service-prod
  tags:
    - payments
    - go
    - grpc
  links:
    - url: https://grafana.example.com/d/payments
      title: Dashboard
      icon: dashboard
spec:
  type: service
  lifecycle: production
  owner: group:default/payments-team
  system: system:default/payments-platform
  dependsOn:
    - component:default/postgres-payments
    - resource:default/payments-s3-bucket
  providesApis:
    - api:default/payments-api-v2
  consumesApis:
    - api:default/fraud-detection-api
---
apiVersion: backstage.io/v1alpha1
kind: API
metadata:
  name: payments-api-v2
  description: "REST API for payment processing"
spec:
  type: openapi
  lifecycle: production
  owner: group:default/payments-team
  system: system:default/payments-platform
  definition:
    $text: ./openapi/payments-v2.yaml
```

### Required Fields

For ALL entities:
- `apiVersion` — `backstage.io/v1alpha1` or `backstage.io/v1beta1`
- `kind` — one of the standard kinds
- `metadata.name` — must match `[a-z0-9A-Z]([a-z0-9A-Z-_.]*[a-z0-9A-Z])?`, max 63 chars

For Components specifically:
- `spec.type` — string (convention-based)
- `spec.lifecycle` — string (convention-based, usually `experimental`/`production`/`deprecated`)
- `spec.owner` — entity reference to a User or Group

---

## Annotations — The Extension Mechanism

Annotations are `metadata.annotations` key-value pairs. They extend entity metadata for plugins:

```yaml
metadata:
  annotations:
    # --- GitHub integration ---
    github.com/project-slug: my-org/my-repo
    github.com/team-slug: my-org/my-team
    
    # --- TechDocs ---
    backstage.io/techdocs-ref: dir:.
    # or: url:https://github.com/my-org/my-repo/tree/main/docs
    
    # --- Kubernetes plugin ---
    backstage.io/kubernetes-id: my-service
    backstage.io/kubernetes-namespace: production
    
    # --- CI/CD ---
    jenkins.io/github-folder: my-org/my-service
    
    # --- Source location (auto-set by processors) ---
    backstage.io/source-location: url:https://github.com/my-org/my-repo/tree/main
    backstage.io/managed-by-location: url:https://github.com/my-org/my-repo/blob/main/catalog-info.yaml
    backstage.io/managed-by-origin-location: url:...
    
    # --- Lifecycle and ownership helpers ---
    backstage.io/edit-url: https://github.com/my-org/my-repo/edit/main/catalog-info.yaml
```

The `backstage.io/source-location` and `backstage.io/managed-by-location` annotations are auto-injected by the `AnnotationProcessor` — you should not set them manually.

---

## Entity Processors — The Processing Pipeline

A processor is a TypeScript class implementing `CatalogProcessor`. The built-in processors run in a fixed order:

### 1. BuiltinKindsEntityProcessor

Validates that an entity's `kind` matches a known schema and that required `spec` fields are present. If validation fails, the entity is rejected with an error.

### 2. PlaceholderProcessor

Resolves `$text`, `$yaml`, and `$json` placeholders in entity fields:

```yaml
spec:
  definition:
    $text: ./openapi/spec.yaml   # inlines the file as a string
    # OR
    $yaml: ./openapi/spec.yaml   # inlines as parsed YAML object
    # OR
    $json: ./schema.json         # inlines as parsed JSON object
```

This lets you keep large OpenAPI specs in a separate file and reference them from the catalog entity.

### 3. AnnotationProcessor

Injects `backstage.io/source-location` and `backstage.io/managed-by-location` based on the Location that triggered ingestion. This is how the UI knows where to send you to edit the catalog-info.yaml.

### 4. RelationTransformerProcessor

Reads `spec.owner`, `spec.system`, `spec.dependsOn`, `spec.providesApis`, `spec.consumesApis` and emits relations into the catalog graph. This is what powers the "Dependencies" graph in the entity page.

### Writing a Custom Processor

```typescript
import {
  CatalogProcessor,
  CatalogProcessorEmit,
  LocationSpec,
} from '@backstage/plugin-catalog-backend';
import { Entity } from '@backstage/catalog-model';

export class MyAnnotationEnricher implements CatalogProcessor {
  getProcessorName() {
    return 'MyAnnotationEnricher';
  }

  async processEntity(
    entity: Entity,
    location: LocationSpec,
    emit: CatalogProcessorEmit,
  ): Promise<boolean> {
    if (entity.kind !== 'Component') return true;
    
    // Add a custom annotation based on the owner
    const owner = entity.spec?.owner as string | undefined;
    if (owner?.startsWith('group:default/team-')) {
      entity.metadata.annotations = {
        ...entity.metadata.annotations,
        'my-company.com/slack-channel': `#${owner.replace('group:default/team-', '')}`,
      };
    }
    
    return true;  // true = continue processing; false = stop chain
  }
}
```

Register in the new backend system:

```typescript
// plugins/catalog-backend-module-my-enricher/src/module.ts
import { catalogProcessingExtensionPoint } from '@backstage/plugin-catalog-node/alpha';
import { createBackendModule } from '@backstage/backend-plugin-api';
import { MyAnnotationEnricher } from './MyAnnotationEnricher';

export const catalogModuleMyEnricher = createBackendModule({
  pluginId: 'catalog',
  moduleId: 'my-annotation-enricher',
  register(env) {
    env.registerInit({
      deps: {
        catalog: catalogProcessingExtensionPoint,
      },
      async init({ catalog }) {
        catalog.addProcessor(new MyAnnotationEnricher());
      },
    });
  },
});
```

---

## Location Entities

A `Location` entity is a pointer to other entity files. It is the root of an ingestion tree:

```yaml
apiVersion: backstage.io/v1alpha1
kind: Location
metadata:
  name: team-platform-components
spec:
  type: url
  targets:
    - https://github.com/my-org/service-a/blob/main/catalog-info.yaml
    - https://github.com/my-org/service-b/blob/main/catalog-info.yaml
    - https://github.com/my-org/library-c/blob/main/catalog-info.yaml
```

You can also point a location at another location file (nesting is supported):

```yaml
spec:
  type: url
  target: https://github.com/my-org/catalog-root/blob/main/all-locations.yaml
```

The catalog backend recursively processes location entries, following each pointer and ingesting what it finds.

---

## GitHub Discovery Provider

Manually registering every repo is not scalable. The GitHub discovery provider scans an entire GitHub organisation and auto-registers any file matching a configured path:

### Configuration

```yaml
# app-config.yaml
catalog:
  providers:
    github:
      # arbitrary key — can have multiple configs
      my-org-prod:
        organization: my-org
        catalogPath: /catalog-info.yaml
        filters:
          branch: main
          repository: '.*'          # regex — empty string matches all
        schedule:
          frequency: { minutes: 30 }
          timeout: { minutes: 3 }
      
      # Only infrastructure repos (name starts with "infra-")
      my-org-infra:
        organization: my-org
        catalogPath: /catalog-info.yaml
        filters:
          branch: main
          repository: '^infra-.*'
```

### How It Works

The discovery provider calls the GitHub API's repository listing endpoint for the configured org. For each repository, it checks if the catalogPath file exists and, if so, emits a Location entity pointing to it. The catalog then ingests the entity from that URL.

GitHub app credentials are needed for private repos:

```yaml
integrations:
  github:
    - host: github.com
      apps:
        - appId: ${GITHUB_APP_ID}
          privateKey: ${GITHUB_APP_PRIVATE_KEY}
          webhookSecret: ${GITHUB_WEBHOOK_SECRET}
          clientId: ${GITHUB_APP_CLIENT_ID}
          clientSecret: ${GITHUB_APP_CLIENT_SECRET}
```

### Webhook-Driven Refresh

Instead of polling, you can configure GitHub webhooks to push events to Backstage when a repo changes:

```yaml
# app-config.yaml
catalog:
  providers:
    github:
      my-org:
        webhooks:
          secret: ${GITHUB_WEBHOOK_SECRET}
```

The backend exposes a `/api/catalog/github/webhook` endpoint that processes push events and triggers immediate re-ingestion.

---

## Ownership Model

Ownership is central to the catalog — it answers "who is responsible for this component?"

### Owner Types

```yaml
spec:
  owner: group:default/platform-team  # a team
  owner: user:default/john.doe        # an individual (usually for personal projects)
```

Convention: use `group:` ownership for production services. Use `user:` only for experimental/personal components.

### Group Hierarchy

Groups form a tree. A child group's members inherit ownership responsibilities from parent groups:

```yaml
# Parent team
apiVersion: backstage.io/v1alpha1
kind: Group
metadata:
  name: engineering
spec:
  type: department
  children:
    - group:default/platform-team
    - group:default/payments-team
  members: []  # department-level has no direct members

---
apiVersion: backstage.io/v1alpha1
kind: Group
metadata:
  name: platform-team
spec:
  type: team
  parent: group:default/engineering
  children: []
  members:
    - user:default/alice
    - user:default/bob
```

### Users

```yaml
apiVersion: backstage.io/v1alpha1
kind: User
metadata:
  name: alice
spec:
  profile:
    displayName: Alice Smith
    email: alice@example.com
    picture: https://avatars.example.com/alice
  memberOf:
    - group:default/platform-team
```

User entities are typically auto-synced from an LDAP/Okta/GitHub provider rather than hand-written. The `@backstage/plugin-catalog-backend-module-github-org` module syncs GitHub org members to User and Group entities automatically.

---

## Catalog API — Querying Entities

The catalog exposes a REST API at `/api/catalog`. Key endpoints:

```bash
# List all entities
GET /api/catalog/entities

# Filter by kind
GET /api/catalog/entities?filter=kind=Component

# Filter by multiple fields
GET /api/catalog/entities?filter=kind=Component,spec.lifecycle=production

# Get a specific entity
GET /api/catalog/entities/by-name/component/default/my-service

# Search entities (full text)
GET /api/catalog/entities/by-query?fullTextFilter=payment

# Get relations
GET /api/catalog/entities/by-name/component/default/my-service/relations
```

The catalog client in TypeScript:

```typescript
import { catalogApiRef } from '@backstage/plugin-catalog-react';
import { useApi } from '@backstage/core-plugin-api';

function MyComponent() {
  const catalogApi = useApi(catalogApiRef);
  
  useEffect(() => {
    catalogApi.getEntities({
      filter: { kind: 'Component', 'spec.lifecycle': 'production' },
    }).then(({ items }) => setComponents(items));
  }, []);
}
```

---

## Orphaned Entities

An entity becomes "orphaned" when its Location is deleted or when the GitHub provider can no longer find its catalog-info.yaml file (e.g., the repo was archived). Orphaned entities remain in the catalog but are marked with an `Orphan` status and shown with a warning in the UI.

You can configure automatic cleanup:

```yaml
catalog:
  orphanStrategy: delete   # or "keep" (default)
```

---

## Checkpoint

1. What are the three `$` placeholder types that `PlaceholderProcessor` resolves? When would you use `$yaml` vs `$text`?
2. Write a `catalog-info.yaml` for a service called `auth-service` owned by `team:default/auth-team`, in the `auth-platform` system, that provides an API called `auth-api-v1`.
3. How does the GitHub discovery provider know which repos to scan? What does it emit?
4. What is the difference between `spec.dependsOn` and `spec.consumesApis`?
5. A `Component` has `spec.owner: group:default/platform-team` but no `Group` entity with that name exists. What happens in the catalog?
6. What annotation would you add to a Component entity to allow the Kubernetes plugin to show its pod statuses?
7. How do you configure the GitHub discovery provider to only scan repos whose names start with `svc-`?
8. What happens to an entity when the Location pointing to it is deleted?

➡ Next: **TechDocs & MkDocs** — generating, building, and hosting documentation alongside your software catalog.
