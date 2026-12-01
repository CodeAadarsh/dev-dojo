#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/03-scaffolder-template-params"
mkdir -p "$WORK_DIR"

echo "==> Setting up: Scaffolder Template Parameters"

cat > "$WORK_DIR/template.yaml" << 'YAML'
apiVersion: scaffolder.backstage.io/v1beta3
kind: Template
metadata:
  name: create-data-pipeline
  title: Data Pipeline
  description: "Creates a new data pipeline with Airflow DAGs and dbt models"
  tags:
    - python
    - data
    - airflow
spec:
  type: pipeline
  owner: group:default/data-platform-team
  parameters:
    - title: Pipeline Details
      required: "name"
      properties:
        name:
          title: Pipeline name
          type: text
          description: Unique name for this pipeline (lowercase, hyphens only)
        description:
          title: Description
          type: string
          description: What does this pipeline do?
        owner:
          title: Owner team
          type: group
          description: Team responsible for this pipeline
          ui:field: OwnerPicker
          ui:options:
            allowedKinds:
              - Group
        schedule:
          title: Schedule
          description: Cron schedule for the pipeline
          default: "0 2 * * *"
        repoUrl:
          title: Repository
          type: string
          description: Where to publish this pipeline
          ui:field: RepoPicker
          ui:options:
            allowedHosts:
              - github.com
  steps:
    - id: fetch
      name: Fetch template
      action: fetch:template
      input:
        url: ./skeleton
        values:
          name: ${{ parameters.name }}
          owner: ${{ parameters.owner }}
    - id: publish
      name: Publish repository
      action: publish:github
      input:
        allowedHosts: ['github.com']
        repoUrl: ${{ parameters.repoUrl }}
    - id: register
      name: Register in catalog
      action: catalog:register
      input:
        repoContentsUrl: ${{ steps['publish'].output.repoContentsUrl }}
        catalogInfoPath: /catalog-info.yaml
YAML

echo ""
echo "==> Setup complete."
echo ""
echo "    Broken template.yaml is at:"
echo "    $WORK_DIR/template.yaml"
echo ""
echo "    Find and fix the 5 problems in the parameters section,"
echo "    then run: bash verify.sh"
