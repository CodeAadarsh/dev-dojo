# Scaffolder Template Parameters — Solution

## The Five Problems

| # | Location | Broken | Fixed |
|---|----------|--------|-------|
| 1 | `name` field | `type: text` | `type: string` |
| 2 | `repoUrl` field | `ui:field: RepoPicker` | `ui:field: RepoUrlPicker` |
| 3 | `owner` field | `type: group` | `type: string` |
| 4 | `schedule` field | missing `type` | `type: string` |
| 5 | `required` | `"name"` (bare string) | `[name, repoUrl, owner]` (array) |

## Fixed parameters Section

```yaml
  parameters:
    - title: Pipeline Details
      required:
        - name
        - repoUrl
        - owner
      properties:
        name:
          title: Pipeline name
          type: string
          description: Unique name for this pipeline (lowercase, hyphens only)
        description:
          title: Description
          type: string
          description: What does this pipeline do?
        owner:
          title: Owner team
          type: string
          description: Team responsible for this pipeline
          ui:field: OwnerPicker
          ui:options:
            allowedKinds:
              - Group
        schedule:
          title: Schedule
          type: string
          description: Cron schedule for the pipeline
          default: "0 2 * * *"
        repoUrl:
          title: Repository
          type: string
          description: Where to publish this pipeline
          ui:field: RepoUrlPicker
          ui:options:
            allowedHosts:
              - github.com
```

## Explanation

1. **`type: text`** — JSON Schema defines these primitive types: `string`, `integer`, `number`, `boolean`, `array`, `object`, `null`. There is no `text` type.

2. **`ui:field: RepoPicker`** — The correct Backstage field name is `RepoUrlPicker`. It renders a repository URL picker with host validation. `RepoPicker` does not exist.

3. **`type: group`** — `group` is not a JSON Schema type. For entity pickers, use `type: string` and wire the UI via `ui:field: OwnerPicker` (or `EntityPicker`). The `type` describes the data type of the form value (a string containing an entity ref), not the semantic type of the picker.

4. **Missing `type` on `schedule`** — JSON Schema properties should always have a `type`. Without it, the form field defaults to untyped/`any`, which can cause unexpected validation behaviour.

5. **`required: "name"`** — The JSON Schema `required` keyword must be an array. `"name"` is a string, which is silently ignored or causes a schema validation error. The correct form is `required: [name, repoUrl, owner]` or the multi-line YAML list form.

## Verification

```bash
bash verify.sh
```

**Flag: `KUBE{template_params_schema_fixed}`**
