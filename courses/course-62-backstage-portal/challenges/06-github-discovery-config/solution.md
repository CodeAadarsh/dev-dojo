# GitHub Discovery Provider Config — Solution

## Add to app-config.yaml

Replace the `# TODO` comment with:

```yaml
  providers:
    github:
      my-org:
        organization: my-engineering-org
        catalogPath: /catalog-info.yaml
        filters:
          branch: main
          repository: '.*'
        schedule:
          frequency: { minutes: 30 }
          timeout: { minutes: 3 }
```

## Full catalog section after the fix

```yaml
catalog:
  import:
    entityFilename: catalog-info.yaml
    pullRequestBranchName: backstage-integration
  rules:
    - allow: [Component, API, System, Domain, Group, User, Location, Template, Resource]
  locations:
    - type: file
      target: ../../examples/entities.yaml
    - type: url
      target: https://github.com/my-engineering-org/platform-templates/blob/main/all-templates.yaml
  providers:
    github:
      my-org:
        organization: my-engineering-org
        catalogPath: /catalog-info.yaml
        filters:
          branch: main
          repository: '.*'
        schedule:
          frequency: { minutes: 30 }
          timeout: { minutes: 3 }
```

## Explanation

### YAML nesting

The `providers` key is a sibling of `locations` under `catalog:`. Both are at the same indentation level. `github:` is nested under `providers:`, and `my-org:` is the arbitrary provider instance key under `github:`.

### Filter `repository: '.*'`

The `.*` regex matches all repository names. To restrict to repos starting with `svc-`, use `'^svc-.*'`. This is a Go regex evaluated against the GitHub repository name.

### Schedule format

Backstage's schedule format supports:
```yaml
schedule:
  frequency: { minutes: 30 }  # or { seconds: 60 }, { hours: 1 }
  timeout: { minutes: 3 }
  initialDelay: { seconds: 15 }  # optional: wait before first run
```

### Backend module required

This config alone is not enough — you also need to add the GitHub discovery module to the backend:

```typescript
// packages/backend/src/index.ts
backend.add(import('@backstage/plugin-catalog-backend-module-github/alpha'));
```

The config is validated and consumed by this module.

## Verification

```bash
bash verify.sh
```

**Flag: `KUBE{github_discovery_provider_configured}`**
