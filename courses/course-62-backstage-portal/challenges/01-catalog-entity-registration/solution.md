# Catalog Entity Registration — Solution

## The Four Problems

The broken `catalog-info.yaml` had these issues:

```yaml
apiVersion: backstage.io/v2        # WRONG — v2 does not exist
kind: Microservice                  # WRONG — not a valid Backstage kind
metadata:
  name: order-service
spec:
  type: service
  owner: platform-team             # WRONG — missing kind:namespace/ prefix
                                    # MISSING — spec.lifecycle is absent
```

## Fixed catalog-info.yaml

```yaml
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: order-service
  namespace: default
  description: "Manages customer orders and fulfillment"
  tags:
    - go
    - grpc
  annotations:
    github.com/project-slug: my-org/order-service
    backstage.io/techdocs-ref: dir:.
spec:
  type: service
  lifecycle: production
  owner: group:default/platform-team
```

## Changes Made

1. `apiVersion: backstage.io/v2` → `apiVersion: backstage.io/v1alpha1`
   - Valid apiVersions: `backstage.io/v1alpha1` and `backstage.io/v1beta1`
   - `v2` does not exist and would cause the BuiltinKindsEntityProcessor to reject the entity

2. `kind: Microservice` → `kind: Component`
   - Valid kinds: `Component`, `API`, `System`, `Domain`, `Group`, `User`, `Location`, `Resource`, `Template`
   - `Microservice` is not in the standard Backstage entity kind set

3. Added `spec.lifecycle: production`
   - `Component` entities require `spec.lifecycle`
   - Valid values: `experimental`, `production`, `deprecated`

4. `owner: platform-team` → `owner: group:default/platform-team`
   - Owner must be a fully-qualified entity reference: `kind:namespace/name`
   - Bare name `platform-team` is ambiguous — is it a User or Group? Which namespace?

## Verification

```bash
bash verify.sh
```

Expected output:
```
==> Verifying: Catalog Entity Registration

==> All checks passed. catalog-info.yaml is structurally valid.

KUBE{catalog_entity_kind_component_registered}
```

**Flag: `KUBE{catalog_entity_kind_component_registered}`**
