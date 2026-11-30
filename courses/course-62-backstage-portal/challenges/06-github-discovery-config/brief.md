# GitHub Discovery Provider Config

Manually registering every service's `catalog-info.yaml` does not scale. The GitHub discovery provider scans an entire GitHub organization automatically and registers any repository that has a `catalog-info.yaml` file.

The setup script creates a skeleton `app-config.yaml` with the catalog section missing its `providers` block. The integration section and static locations are already present. You need to add the GitHub discovery provider configuration.

## Mission

1. Run `bash setup.sh`
2. Find `~/.kube-dojo-work/backstage-portal/06-github-discovery-config/app-config.yaml`
3. Add the `catalog.providers.github` configuration block with:
   - Provider key: `my-org`
   - `organization: my-engineering-org`
   - `catalogPath: /catalog-info.yaml`
   - `filters.branch: main`
   - `filters.repository: '.*'` (all repositories)
   - `schedule.frequency` of 30 minutes
   - `schedule.timeout` of 3 minutes
4. Run `bash verify.sh`

## Rules of Engagement

- Do not remove the existing `catalog.locations` or `integrations` sections
- The provider key must be `my-org`
- The organization must be `my-engineering-org` exactly

## Why This Matters

Without the discovery provider, you rely on teams manually registering their services. With it, any repo that adds a `catalog-info.yaml` automatically appears in the catalog within the configured schedule interval — no manual step, no central gatekeeper.
