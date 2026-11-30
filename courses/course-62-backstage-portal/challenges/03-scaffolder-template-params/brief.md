# Scaffolder Template Parameters

The Backstage Scaffolder renders a form from the `parameters` section of a Template entity. The form is built using JSON Schema — if the schema is wrong, the form either fails to render or presents incorrect inputs to the developer.

You have a template called `create-data-pipeline` with broken parameters:

1. `name` field uses `type: text` — not a valid JSON Schema type (should be `string`)
2. `repoUrl` field uses `ui:field: RepoPicker` — wrong name (should be `RepoUrlPicker`)
3. `owner` field has `type: group` — not valid JSON Schema (should be `string` with `ui:field: OwnerPicker`)
4. `schedule` field is missing `type` entirely (required by JSON Schema)
5. `required` list is not an array — it's a bare string `"name"` instead of `["name", "repoUrl", "owner"]`

Your job is to fix all five problems in the template YAML, then run the verifier.

## Mission

1. Find the broken template at `~/.kube-dojo-work/backstage-portal/03-scaffolder-template-params/template.yaml`
2. Fix all five problems
3. Run the verifier: `bash verify.sh`

## Rules of Engagement

- The template entity structure (`apiVersion`, `kind`, `metadata.name`, `spec.steps`) must not be changed
- Only fix the `parameters` section
- Valid JSON Schema primitive types: `string`, `integer`, `number`, `boolean`, `array`, `object`

## Why This Matters

Broken template parameters cause the Scaffolder UI to render an unusable form or crash. JSON Schema validation happens at form-render time — the platform engineer is responsible for getting it right before publishing the template.
