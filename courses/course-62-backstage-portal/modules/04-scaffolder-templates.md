# Scaffolder Templates — Golden Paths with the Software Scaffolder

> **Module 04 · Course 62** — The Scaffolder is Backstage's service creator. A `Template` entity defines a parameterised workflow: collect input from the developer (via a form), run a sequence of actions (create files from templates, push to GitHub, register the entity in the catalog), and deliver a new repo that follows your golden path standards. This module covers the Template entity schema, the `${{ parameters }}` syntax, the built-in actions, and how to write custom actions.

---

## The Template Entity

A template is a Backstage entity with `kind: Template`:

```yaml
apiVersion: scaffolder.backstage.io/v1beta3
kind: Template
metadata:
  name: create-go-service
  title: Go Microservice
  description: >
    Creates a new Go microservice with gRPC, Prometheus metrics,
    structured logging, Dockerfile, Helm chart, and catalog registration.
  tags:
    - go
    - grpc
    - recommended
  annotations:
    backstage.io/techdocs-ref: dir:.
spec:
  type: service
  owner: group:default/platform-team
  parameters:          # form steps shown to the user
    - title: Service Details
      required:
        - name
        - owner
      properties:
        name:
          title: Service name
          type: string
          description: Unique identifier for the service (lowercase, hyphens only)
          ui:field: EntityNamePicker
          ui:autofocus: true
        description:
          title: Description
          type: string
          description: What does this service do?
        owner:
          title: Owner
          type: string
          description: Team or person responsible for this service
          ui:field: OwnerPicker
          ui:options:
            allowedKinds:
              - Group
        system:
          title: System
          type: string
          description: The system this service belongs to
          ui:field: EntityPicker
          ui:options:
            allowedKinds:
              - System
    - title: Repository Settings
      required:
        - repoUrl
      properties:
        repoUrl:
          title: Repository Location
          type: string
          ui:field: RepoUrlPicker
          ui:options:
            allowedHosts:
              - github.com
        defaultBranch:
          title: Default branch
          type: string
          default: main
  steps:
    - id: fetch-template
      name: Fetch template files
      action: fetch:template
      input:
        url: ./skeleton          # a directory next to this template file
        values:
          name: ${{ parameters.name }}
          description: ${{ parameters.description }}
          owner: ${{ parameters.owner }}
          system: ${{ parameters.system }}
          repoUrl: ${{ parameters.repoUrl }}
    - id: publish
      name: Publish to GitHub
      action: publish:github
      input:
        allowedHosts: ['github.com']
        description: ${{ parameters.description }}
        repoUrl: ${{ parameters.repoUrl }}
        defaultBranch: ${{ parameters.defaultBranch }}
        repoVisibility: private
        gitCommitMessage: "chore: initial scaffold by Backstage"
    - id: register
      name: Register in Catalog
      action: catalog:register
      input:
        repoContentsUrl: ${{ steps['publish'].output.repoContentsUrl }}
        catalogInfoPath: /catalog-info.yaml
  output:
    links:
      - title: Repository
        url: ${{ steps['publish'].output.remoteUrl }}
      - title: Open in Catalog
        url: ${{ steps['register'].output.catalogInfoUrl }}
```

---

## The `${{ parameters }}` Syntax

The Scaffolder uses Nunjucks as its template engine. Expressions are evaluated at step execution time:

```yaml
# Reference a parameter value
${{ parameters.name }}

# Reference a step's output
${{ steps['publish'].output.remoteUrl }}

# Reference a step by id with dot notation (also valid)
${{ steps.publish.output.remoteUrl }}

# String interpolation inside a string value
repoUrl: https://github.com/my-org/${{ parameters.name }}-service

# Conditionals (Nunjucks)
${{ "production" if parameters.lifecycle == "prod" else "experimental" }}

# Filters
${{ parameters.name | lower | replace(" ", "-") }}

# Default values
${{ parameters.namespace | default("default") }}
```

The template syntax is ONLY evaluated in `steps[*].input` fields and `output` fields — not in `parameters` definitions.

---

## Skeleton Directory — File Templates

The `skeleton/` directory contains the template files. Files use the same `${{ }}` syntax with a different delimiter so they don't conflict with other template engines:

```
skeleton/
├── catalog-info.yaml      # becomes the catalog entity
├── README.md
├── Dockerfile
├── go.mod
├── cmd/
│   └── server/
│       └── main.go
├── internal/
│   └── handler/
│       └── health.go
├── helm/
│   └── Chart.yaml
└── .github/
    └── workflows/
        └── ci.yml
```

Example `skeleton/catalog-info.yaml`:

```yaml
apiVersion: backstage.io/v1alpha1
kind: Component
metadata:
  name: ${{ values.name }}
  description: ${{ values.description }}
  annotations:
    github.com/project-slug: ${{ values.repoUrl | parseRepoUrl | pick('owner') }}/${{ values.repoUrl | parseRepoUrl | pick('repo') }}
    backstage.io/techdocs-ref: dir:.
spec:
  type: service
  lifecycle: experimental
  owner: ${{ values.owner }}
  system: ${{ values.system }}
```

Example `skeleton/go.mod`:

```
module github.com/${{ values.repoUrl | parseRepoUrl | pick('owner') }}/${{ values.name }}

go 1.22
```

The `fetch:template` action renders all files in the skeleton through the Nunjucks engine and writes them to the scaffolder's workspace. Binary files are copied as-is without rendering.

---

## Built-in Scaffolder Actions

### fetch:plain

Download files from a URL (no templating):

```yaml
- id: fetch-base
  action: fetch:plain
  input:
    url: https://github.com/my-org/template-base/tree/main/skeleton
    targetPath: .
```

### fetch:template

Download and template-render files:

```yaml
- id: fetch
  action: fetch:template
  input:
    url: ./skeleton
    values:
      name: ${{ parameters.name }}
      owner: ${{ parameters.owner }}
    copyWithoutRender:
      - ".github/workflows/*.yml"   # skip rendering for these
```

### publish:github

Create a new GitHub repository and push the workspace:

```yaml
- id: publish
  action: publish:github
  input:
    allowedHosts: ['github.com']
    description: ${{ parameters.description }}
    repoUrl: ${{ parameters.repoUrl }}
    repoVisibility: private          # or public, internal
    defaultBranch: main
    gitAuthorName: Backstage Bot
    gitAuthorEmail: backstage@example.com
    gitCommitMessage: "chore: initial scaffold"
    topics:
      - ${{ parameters.owner | parseEntityRef | pick('name') }}
      - go
    # Branch protection
    requireBranchesToBeUpToDate: true
    bypassPullRequestAllowances:
      apps: []
      teams: ['platform-team']
```

Output: `{ remoteUrl, repoContentsUrl, commitHash }`

### publish:gitlab / publish:bitbucket / publish:azureRepos

Same pattern for other hosting providers.

### catalog:register

Register the new entity into the Backstage catalog:

```yaml
- id: register
  action: catalog:register
  input:
    repoContentsUrl: ${{ steps['publish'].output.repoContentsUrl }}
    catalogInfoPath: /catalog-info.yaml   # path within the repo
```

Output: `{ entityRef, catalogInfoUrl }`

### github:actions:dispatch

Trigger a GitHub Actions workflow:

```yaml
- id: trigger-deploy
  action: github:actions:dispatch
  input:
    repoUrl: ${{ parameters.repoUrl }}
    workflowId: deploy.yml
    branchOrTagName: main
    workflowInputs:
      environment: staging
```

### debug:log

Log a message (useful for debugging templates):

```yaml
- id: log
  action: debug:log
  input:
    message: "Creating service: ${{ parameters.name }}"
    listWorkspace: true   # dump workspace contents to log
```

---

## Custom Scaffolder Actions

Built-in actions cover common cases. For company-specific logic, write a custom action.

### Defining a Custom Action

```typescript
// plugins/scaffolder-backend-module-acme/src/actions/createPagerDutyService.ts
import { createTemplateAction } from '@backstage/plugin-scaffolder-node';
import { z } from 'zod';

export const createPagerDutyServiceAction = () => {
  return createTemplateAction({
    id: 'acme:pagerduty:create-service',
    description: 'Creates a PagerDuty service for a new component',
    schema: {
      input: z.object({
        name: z.string().describe('The service name in PagerDuty'),
        escalationPolicyId: z.string().describe('PagerDuty escalation policy ID'),
        teamId: z.string().optional().describe('PagerDuty team ID'),
      }),
      output: z.object({
        serviceId: z.string(),
        serviceUrl: z.string(),
      }),
    },
    async handler(ctx) {
      const { name, escalationPolicyId, teamId } = ctx.input;
      
      ctx.logger.info(`Creating PagerDuty service: ${name}`);
      
      // Real implementation would call the PagerDuty API
      const response = await fetch('https://api.pagerduty.com/services', {
        method: 'POST',
        headers: {
          Authorization: `Token token=${process.env.PAGERDUTY_API_KEY}`,
          'Content-Type': 'application/json',
          Accept: 'application/vnd.pagerduty+json;version=2',
        },
        body: JSON.stringify({
          service: {
            name,
            escalation_policy: { id: escalationPolicyId, type: 'escalation_policy_reference' },
            teams: teamId ? [{ id: teamId, type: 'team_reference' }] : [],
          },
        }),
      });
      
      if (!response.ok) {
        throw new Error(`PagerDuty API error: ${response.statusText}`);
      }
      
      const { service } = await response.json();
      
      ctx.output('serviceId', service.id);
      ctx.output('serviceUrl', service.html_url);
    },
  });
};
```

### Registering the Custom Action

```typescript
// plugins/scaffolder-backend-module-acme/src/module.ts
import { scaffolderActionsExtensionPoint } from '@backstage/plugin-scaffolder-node/alpha';
import { createBackendModule } from '@backstage/backend-plugin-api';
import { createPagerDutyServiceAction } from './actions/createPagerDutyService';

export const scaffolderModuleAcme = createBackendModule({
  pluginId: 'scaffolder',
  moduleId: 'acme',
  register(env) {
    env.registerInit({
      deps: {
        scaffolder: scaffolderActionsExtensionPoint,
      },
      async init({ scaffolder }) {
        scaffolder.addActions(createPagerDutyServiceAction());
      },
    });
  },
});
```

Then in `packages/backend/src/index.ts`:

```typescript
backend.add(import('../plugins/scaffolder-backend-module-acme/src/module'));
```

---

## Using the Custom Action in a Template

```yaml
steps:
  - id: create-pagerduty
    name: Create PagerDuty Service
    action: acme:pagerduty:create-service
    input:
      name: ${{ parameters.name }}
      escalationPolicyId: ${{ parameters.escalationPolicyId }}
      teamId: ${{ parameters.teamId }}
  
  - id: publish
    name: Publish to GitHub
    action: publish:github
    input:
      repoUrl: ${{ parameters.repoUrl }}
      description: ${{ parameters.description }}
```

---

## Template Testing

Test templates locally with the scaffolder dry-run endpoint:

```bash
# Install the CLI
npm install -g @backstage/create-app

# Dry-run a template
curl -X POST http://localhost:7007/api/scaffolder/v2/tasks \
  -H "Content-Type: application/json" \
  -H "Authorization: Bearer $TOKEN" \
  -d '{
    "templateRef": "template:default/create-go-service",
    "values": {
      "name": "test-service",
      "owner": "group:default/platform-team"
    },
    "dryRun": true
  }'
```

For unit testing custom actions:

```typescript
import { createMockActionContext } from '@backstage/plugin-scaffolder-node/testUtils';
import { createPagerDutyServiceAction } from './createPagerDutyService';

describe('createPagerDutyServiceAction', () => {
  it('calls the PagerDuty API and outputs serviceId', async () => {
    const action = createPagerDutyServiceAction();
    const ctx = createMockActionContext({
      input: {
        name: 'test-service',
        escalationPolicyId: 'P123ABC',
      },
    });
    
    global.fetch = jest.fn().mockResolvedValue({
      ok: true,
      json: () => Promise.resolve({ service: { id: 'SVC123', html_url: 'https://...' } }),
    });
    
    await action.handler(ctx);
    
    expect(ctx.output).toHaveBeenCalledWith('serviceId', 'SVC123');
  });
});
```

---

## Checkpoint

1. What is the difference between `fetch:plain` and `fetch:template`?
2. In a skeleton file, what is the template expression to get the GitHub org from `repoUrl` using `parseRepoUrl`?
3. What does `catalog:register` do? What input does it need and what does it output?
4. What JSON Schema type would you use for a boolean parameter, and what `ui:widget` renders it as a toggle?
5. Write a `parameters` section with a required string field `name`, an optional string field `description`, and an `owner` field using the `OwnerPicker` ui:field.
6. Where does the `steps` Nunjucks context come from? Can you reference a step's output in a later step's input?
7. What is `createTemplateAction` and what are its three schema parts?
8. How do you register a custom scaffolder action in the new backend system?

➡ Next: **Plugin Development** — building your own frontend and backend Backstage plugins from scratch.
