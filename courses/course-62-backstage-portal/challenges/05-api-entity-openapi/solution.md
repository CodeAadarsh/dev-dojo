# API Entity with OpenAPI Spec — Solution

## api-entity.yaml

```yaml
apiVersion: backstage.io/v1alpha1
kind: API
metadata:
  name: inventory-api
  namespace: default
  description: "REST API for inventory management — tracks products across warehouses"
  tags:
    - rest
    - openapi
spec:
  type: openapi
  lifecycle: production
  owner: group:default/inventory-team
  system: system:default/inventory-platform
  definition:
    $text: ./openapi.yaml
```

## Updated component.yaml

Add `spec.providesApis` to the existing spec block:

```yaml
spec:
  type: service
  lifecycle: production
  owner: group:default/inventory-team
  system: system:default/inventory-platform
  providesApis:
    - api:default/inventory-api
```

## Explanation

### API entity `spec.definition`

The `$text` placeholder tells the catalog's `PlaceholderProcessor` to inline the contents of `./openapi.yaml` as a string. This is the recommended approach for large OpenAPI specs — keep the YAML separate, reference it from the entity.

You can also inline a small spec directly:

```yaml
spec:
  definition: |
    openapi: "3.0.3"
    info:
      title: My API
      version: "1.0"
    paths: {}
```

### `spec.providesApis`

The `providesApis` field is an array of entity references. The catalog's `RelationTransformerProcessor` reads this and creates a bidirectional relation:

```
inventory-service  --providesApis-->  inventory-api
inventory-api      --apiProvidedBy--> inventory-service
```

This powers the "API" tab on the inventory-service entity page and the "Provided by" section on the API entity page.

### Fully-qualified references

`api:default/inventory-api` is preferred over just `inventory-api` because:
- It is unambiguous (kind `API`, namespace `default`, name `inventory-api`)
- If you have both a Component and an API named `inventory-api`, the unqualified name would be ambiguous

## Verification

```bash
bash verify.sh
```

**Flag: `KUBE{api_entity_openapi_linked_to_component}`**
