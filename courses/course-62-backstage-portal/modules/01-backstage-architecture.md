# Backstage Architecture — Frontend, Backend, Catalog, and the Entity Model

> **Module 01 · Course 62** — Backstage is not a "portal" in the traditional sense — it is a framework for building a developer portal. Understanding its architecture is prerequisite to everything else: how the React plugin system composes a UI, how the Express backend plugin system extends the API, how the catalog ingests entities from arbitrary sources, and what those entities represent.

---

## The Backstage Monorepo

Backstage is a TypeScript monorepo. The canonical way to run it is `npx @backstage/create-app` which scaffolds:

```
my-backstage/
├── packages/
│   ├── app/          # Frontend (React SPA)
│   └── backend/      # Backend (Node.js/Express)
├── plugins/          # Custom plugins go here
├── app-config.yaml   # Static config (dev)
├── app-config.production.yaml  # Prod config overrides
└── package.json      # Yarn workspaces root
```

The monorepo uses Yarn workspaces. The `app` and `backend` packages are the runnable artifacts; everything else is a library dependency.

---

## The Frontend — React Plugin System

The Backstage frontend is a React SPA. Its extensibility model is built around three concepts:

### 1. Plugin

A plugin is a named unit of UI functionality:

```typescript
// plugins/my-plugin/src/plugin.ts
import { createPlugin } from '@backstage/core-plugin-api';

export const myPlugin = createPlugin({
  id: 'my-plugin',
  apis: [],
});
```

A plugin owns routes, components, and API references. It does not render itself — the app wires it in.

### 2. Routes

A plugin exports a `RouteRef` and one or more `createRoutableExtension` calls:

```typescript
import { createRoutableExtension, createRouteRef } from '@backstage/core-plugin-api';

export const rootRouteRef = createRouteRef({ id: 'my-plugin' });

export const MyPluginPage = myPlugin.provide(
  createRoutableExtension({
    name: 'MyPluginPage',
    component: () => import('./components/MyPage').then(m => m.MyPage),
    mountPoint: rootRouteRef,
  }),
);
```

### 3. App wiring

In `packages/app/src/App.tsx`, the app wires plugins to URL paths:

```typescript
import { MyPluginPage } from '@internal/plugin-my-plugin';

const routes = (
  <FlatRoutes>
    <Route path="/catalog" element={<CatalogIndexPage />} />
    <Route path="/my-plugin" element={<MyPluginPage />} />
  </FlatRoutes>
);
```

The app is the integrator. Plugins are composable into it.

### API References

Frontend plugins communicate through typed API references:

```typescript
// Define the API interface
export interface MyApi {
  getData(): Promise<MyData[]>;
}

export const myApiRef = createApiRef<MyApi>({
  id: 'plugin.my-plugin.service',
});

// Implement it
export class MyApiClient implements MyApi {
  async getData() { /* ... */ }
}

// Register the implementation in the app
createApiFactory({
  api: myApiRef,
  deps: { discoveryApi: discoveryApiRef },
  factory: ({ discoveryApi }) => new MyApiClient({ discoveryApi }),
});
```

One plugin exposes an `ApiRef`; another plugin depends on it. This is how the catalog frontend talks to the catalog backend.

---

## The Backend — Express Plugin System

The Backstage backend is a Node.js application running Express. It composes plugins in the same way the frontend does, but the composition surface is HTTP routers.

### New Backend System (Backstage ≥ 1.24)

The recommended approach uses the new backend system with module exports:

```typescript
// packages/backend/src/index.ts
import { createBackend } from '@backstage/backend-defaults';

const backend = createBackend();

// Add built-in features
backend.add(import('@backstage/plugin-catalog-backend/alpha'));
backend.add(import('@backstage/plugin-scaffolder-backend/alpha'));
backend.add(import('@backstage/plugin-techdocs-backend/alpha'));
backend.add(import('@backstage/plugin-auth-backend/alpha'));

// Add a custom plugin
backend.add(import('../plugins/my-custom-plugin-backend'));

backend.start();
```

Each `import(...)` call is a backend feature — it registers its own routes, processors, event handlers, and service dependencies.

### Old Backend System (Legacy)

Pre-1.24, backends used an explicit Express router:

```typescript
// plugins/my-plugin-backend/src/plugin.ts
import { createRouter } from '@backstage/core';
import express from 'express';
import Router from 'express-promise-router';

export async function createPlugin(
  env: PluginEnvironment,
): Promise<express.Router> {
  const router = Router();
  
  router.get('/health', (_, res) => res.json({ status: 'ok' }));
  router.get('/data', async (req, res) => {
    const data = await env.database.getAll();
    res.json(data);
  });
  
  return router;
}
```

Then in `packages/backend/src/index.ts`:

```typescript
const myPlugin = useHotMemoize(module, () => createPlugin(createEnv('my-plugin')));
apiRouter.use('/my-plugin', await myPlugin);
```

---

## Catalog Ingestion Pipeline

The catalog is Backstage's most important subsystem. It ingests `catalog-info.yaml` files from various sources and builds a live graph of entities.

### Ingestion Flow

```
Source (GitHub, URL, ConfigMap, etc.)
        │
        ▼
  LocationEntity  ←── this is what you register
        │
        ▼
  EntityProvider  ←── pushes raw entity data into the pipeline
        │
        ▼
  EntityProcessor ←── mutates/validates/enriches entities
  (chain of N)
        │
        ▼
  Stitcher        ←── resolves cross-entity relations
        │
        ▼
  Catalog Database (PostgreSQL or SQLite)
        │
        ▼
  Catalog API     ←── served to the frontend via HTTP
```

### Location Entity

A `Location` entity tells the catalog WHERE to find other entities:

```yaml
apiVersion: backstage.io/v1alpha1
kind: Location
metadata:
  name: example-components
spec:
  targets:
    - ./catalog-info.yaml
    - https://github.com/my-org/my-repo/blob/main/catalog-info.yaml
```

You can also register a URL directly (without writing a Location entity file) through the UI's "Register Existing Component" flow.

### Entity Processors

The processing pipeline is a chain of `CatalogProcessor` implementations:

```typescript
export interface CatalogProcessor {
  getProcessorName(): string;
  
  // Called for each entity — can mutate or emit relations
  async processEntity?(
    entity: Entity,
    location: LocationSpec,
    emit: CatalogProcessorEmit,
    cache: CatalogProcessorCache,
  ): Promise<boolean>;
  
  // Called to validate entity kinds
  async validateEntityKind?(entity: Entity): Promise<boolean>;
  
  // Called to read a location and emit entities
  async readLocation?(
    location: LocationSpec,
    optional: boolean,
    emit: CatalogProcessorEmit,
    parser: CatalogProcessorParser,
    cache: CatalogProcessorCache,
  ): Promise<boolean>;
}
```

Built-in processors include `BuiltinKindsEntityProcessor` (validates standard kinds), `PlaceholderProcessor` (resolves `$text`, `$yaml`, `$json` placeholders), and `AnnotationProcessor` (processes standard annotations).

---

## The Entity Model

Backstage's catalog has a well-defined entity model. All entities share a common envelope:

```yaml
apiVersion: backstage.io/v1alpha1   # or v1beta1
kind: Component                      # the entity kind
metadata:
  name: my-service                   # required, must be unique within namespace+kind
  namespace: default                 # optional, default is "default"
  description: "What this does"
  labels:                            # arbitrary key-value, used in queries
    team: platform
  annotations:                       # well-known and custom annotations
    backstage.io/techdocs-ref: dir:.
    github.com/project-slug: my-org/my-service
  tags:                              # searchable tags
    - go
    - grpc
  links:                             # external links shown in the UI
    - url: https://grafana.example.com
      title: Grafana Dashboard
      icon: dashboard
spec:
  type: service                      # kind-specific spec
  lifecycle: production
  owner: team:platform-team
```

### Standard Entity Kinds

| Kind | Purpose | Key spec fields |
|------|---------|----------------|
| `Component` | A software artifact (service, library, website, etc.) | `type`, `lifecycle`, `owner`, `system`, `dependsOn`, `providesApis`, `consumesApis` |
| `API` | An API surface (REST, gRPC, GraphQL, OpenAPI) | `type`, `lifecycle`, `owner`, `system`, `definition` |
| `System` | A collection of related Components and APIs | `owner`, `domain` |
| `Domain` | A business domain grouping Systems | `owner` |
| `Group` | An organisational unit (team, department) | `type`, `parent`, `children`, `members` |
| `User` | An individual (linked to their auth identity) | `profile`, `memberOf` |
| `Location` | A pointer to other entity files | `type`, `target`, `targets` |
| `Resource` | An infrastructure resource (database, S3 bucket, etc.) | `type`, `owner`, `system`, `dependsOn` |
| `Template` | A Scaffolder template for creating new software | `type`, `parameters`, `steps`, `output` |

### Component Types

The `Component` kind has a `spec.type` that is convention-based (not validated by default):

| Type | Meaning |
|------|---------|
| `service` | A backend service with an API surface |
| `website` | A frontend/web app |
| `library` | A shared library/package |
| `documentation` | A docs-only component |
| `tool` | A CLI or tooling component |
| `pipeline` | A data/ML pipeline |

### Lifecycle Values

Standard values: `experimental`, `production`, `deprecated`.

---

## Entity Relations

Relations are first-class in the Backstage entity model. They are computed by processors and stitched into the catalog:

```
Component  ──ownerOf──▶  Group
Component  ──partOf───▶  System
System     ──partOf───▶  Domain
Component  ──dependsOn▶  Component / Resource
Component  ──providesApis▶  API
Component  ──consumesApis▶  API
Group      ──parentOf──▶  Group
User       ──memberOf──▶  Group
```

The `spec.owner` field resolves to a `Group` or `User` entity. When you write `owner: team:platform-team`, Backstage resolves it to the `Group` entity with `metadata.name: platform-team` in the `team` namespace (which is just the kind-qualified name).

---

## Backstage Identity

Backstage uses a string-based entity reference system:

```
[kind:]namespace/name
```

Examples:
- `component:default/my-service` — Component "my-service" in namespace "default"
- `group:default/platform-team` — Group "platform-team"
- `user:default/john.doe` — User "john.doe"
- `system:default/payments` — System "payments"

When the namespace is `default` and the kind is implied by context, you can use just the name: `my-service`, `team:platform-team`.

---

## app-config.yaml Deep Dive

The catalog section of `app-config.yaml` controls what the backend ingests:

```yaml
catalog:
  import:
    entityFilename: catalog-info.yaml
    pullRequestBranchName: backstage-integration
  rules:
    - allow: [Component, API, System, Domain, Group, User, Location, Template, Resource]
  locations:
    # Static locations registered at startup
    - type: file
      target: ../../examples/entities.yaml
    - type: url
      target: https://github.com/backstage/backstage/blob/master/packages/catalog-model/examples/all-components.yaml
  providers:
    # GitHub discovery (scans all repos in an org)
    github:
      my-org:
        organization: my-org
        catalogPath: /catalog-info.yaml
        filters:
          branch: main
```

---

## Checkpoint

1. What is the difference between a Backstage `Plugin` and a `Route`? Can a plugin have multiple routes?
2. In the new backend system, what does `backend.add(import('@backstage/plugin-catalog-backend/alpha'))` actually add?
3. What is a `Location` entity and why do you need it? Can you register entities without one?
4. Describe the catalog ingestion pipeline in order: what does each stage do?
5. A `Component` entity has `spec.owner: group:default/my-team`. What must exist in the catalog for this relation to be non-broken?
6. What is the difference between `System`, `Domain`, and `Component`? Give a real-world example mapping three services to these kinds.
7. What is a `createApiRef` and why does the frontend use it instead of direct imports?
8. How does Backstage determine what namespace an entity belongs to if `metadata.namespace` is omitted?

➡ Next: **Software Catalog Setup** — wiring catalog-info.yaml, processors, and GitHub discovery to build a living catalog of your services.
