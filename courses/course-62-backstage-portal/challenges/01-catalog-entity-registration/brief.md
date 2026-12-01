# Catalog Entity Registration

The catalog is only as useful as the entities inside it. Before Backstage can display, link, or relate a component, its `catalog-info.yaml` must be structurally valid.

In this challenge, you'll receive a broken `catalog-info.yaml` for a service called `order-service`. It has four problems:

1. Wrong `apiVersion` — uses `backstage.io/v2` (does not exist)
2. Wrong `kind` — uses `Microservice` (not a valid Backstage kind)
3. Missing `spec.lifecycle` — required for Component entities
4. Invalid owner reference format — `platform-team` instead of `group:default/platform-team`

Your job is to fix all four problems in the YAML file, then run the verifier.

## Mission

1. Find the broken file at `~/.kube-dojo-work/backstage-portal/01-catalog-entity-registration/catalog-info.yaml`
2. Open it and identify the four problems
3. Fix all four problems in place (do not delete and recreate — edit the existing file)
4. Run the verifier: `bash verify.sh`

## Rules of Engagement

- Do not add extra fields — only fix the broken ones
- The service name must remain `order-service`
- The namespace must remain `default`
- Use the standard Backstage entity schema from Module 02

## Example of a valid Component entity

```yaml
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: example-service
spec:
  type: service
  lifecycle: production
  owner: group:default/my-team
```

## Why This Matters

Catalog ingestion fails silently on schema errors — the entity simply doesn't appear, or appears with an error status. Platform engineers must know the exact schema contract so they can diagnose catalog issues quickly.
