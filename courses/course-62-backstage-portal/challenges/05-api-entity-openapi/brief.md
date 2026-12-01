# API Entity with OpenAPI Spec

The Backstage catalog has a first-class `API` entity kind. It represents the API surface of a service — with a type (`openapi`, `grpc`, `graphql`, `asyncapi`) and an inline or referenced API specification. When a Component entity declares `spec.providesApis`, the catalog shows the API tab and builds the dependency graph.

The setup script creates a Component entity for `inventory-service` that has no API entity and no `providesApis` link. Your job is to:

1. Create an API entity called `inventory-api` with type `openapi`
2. Update the Component entity to reference it via `spec.providesApis`

## Mission

1. Run `bash setup.sh`
2. Find the work directory: `~/.kube-dojo-work/backstage-portal/05-api-entity-openapi/`
3. Create `api-entity.yaml` in that directory for an API entity with:
   - `kind: API`
   - `metadata.name: inventory-api`
   - `metadata.namespace: default`
   - `spec.type: openapi`
   - `spec.lifecycle: production`
   - `spec.owner: group:default/inventory-team`
   - `spec.system: system:default/inventory-platform`
   - `spec.definition.$text: ./openapi.yaml` (reference to the existing stub spec)
4. Edit `component.yaml` to add:
   - `spec.providesApis: [api:default/inventory-api]`
5. Run `bash verify.sh`

## Why This Matters

API entities enable the catalog to show API documentation, track which components provide or consume which APIs, and generate API dependency graphs. Without them, the catalog cannot answer "who calls this API?" or "what does this service expose?".
