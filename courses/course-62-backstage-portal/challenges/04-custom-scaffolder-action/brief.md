# Custom Scaffolder Action

The built-in Scaffolder actions cover GitHub, GitLab, and standard file operations. When your company has platform-specific workflows — provisioning a PagerDuty service, registering a service in a CMDB, writing a company-specific config format — you write a custom action.

A custom action is a TypeScript function registered via `createTemplateAction`. The setup script creates a Node.js scaffold with a stub action and a test harness. You need to implement the action body.

## Mission

1. Run `bash setup.sh` to create the scaffold at `~/.kube-dojo-work/backstage-portal/04-custom-scaffolder-action/`
2. Open `src/actions/writeConfig.js` — it has a stub implementation with `TODO` markers
3. Implement the `acme:write-config` action body:
   - Read `ctx.input.serviceName` (string, required)
   - Read `ctx.input.environment` (string, required, one of: `dev`, `staging`, `production`)
   - Read `ctx.input.port` (integer, required)
   - Read `ctx.input.outputPath` (string, optional, defaults to `config.json`)
   - Write a JSON file to the workspace at `ctx.workspacePath + '/' + outputPath` with this structure:
     ```json
     {
       "service": "<serviceName>",
       "environment": "<environment>",
       "port": <port>,
       "generatedAt": "<ISO timestamp>"
     }
     ```
   - Set `ctx.output('configPath', outputPath)` after writing
4. Run `bash verify.sh` — it runs the test harness

## Rules of Engagement

- Only edit `src/actions/writeConfig.js`
- Do not change `src/test-harness.js` or `package.json`
- Use only Node.js built-in modules (`fs`, `path`) and the `ctx` object provided
- The `generatedAt` value must be a valid ISO 8601 timestamp (use `new Date().toISOString()`)

## Why This Matters

Custom actions are the main extension point for encoding company-specific provisioning logic into the golden path. Getting the input schema, workspace path handling, and output declarations right is essential for reliable template pipelines.
