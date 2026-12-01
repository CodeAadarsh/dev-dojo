#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/06-github-discovery-config"
mkdir -p "$WORK_DIR"

echo "==> Setting up: GitHub Discovery Provider Config"

cat > "$WORK_DIR/app-config.yaml" << 'YAML'
app:
  title: My Engineering Portal
  baseUrl: http://localhost:3000

backend:
  baseUrl: http://localhost:7007
  listen:
    port: 7007

integrations:
  github:
    - host: github.com
      apps:
        - appId: ${GITHUB_APP_ID}
          privateKey: ${GITHUB_APP_PRIVATE_KEY}
          webhookSecret: ${GITHUB_WEBHOOK_SECRET}
          clientId: ${GITHUB_APP_CLIENT_ID}
          clientSecret: ${GITHUB_APP_CLIENT_SECRET}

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
  # TODO: Add catalog.providers.github here
YAML

echo ""
echo "==> Setup complete."
echo ""
echo "    app-config.yaml is at: $WORK_DIR/app-config.yaml"
echo ""
echo "    Add the catalog.providers.github configuration block."
echo "    The provider key must be 'my-org', organization: my-engineering-org"
echo ""
echo "    Then run: bash verify.sh"
