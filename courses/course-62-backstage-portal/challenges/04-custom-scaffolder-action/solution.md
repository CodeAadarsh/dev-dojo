# Custom Scaffolder Action — Solution

## Implemented handler

Replace the entire `handler` function in `src/actions/writeConfig.js`:

```javascript
async handler(ctx) {
  const { serviceName, environment, port } = ctx.input;
  const outputPath = ctx.input.outputPath || 'config.json';

  const config = {
    service: serviceName,
    environment: environment,
    port: port,
    generatedAt: new Date().toISOString(),
  };

  const filePath = require('path').join(ctx.workspacePath, outputPath);
  require('fs').writeFileSync(filePath, JSON.stringify(config, null, 2));

  ctx.output('configPath', outputPath);
},
```

## Full completed writeConfig.js

```javascript
'use strict';

const fs = require('fs');
const path = require('path');

function createWriteConfigAction() {
  return {
    id: 'acme:write-config',
    description: 'Writes a JSON service config file to the scaffolder workspace',
    schema: {
      input: {
        required: ['serviceName', 'environment', 'port'],
        properties: {
          serviceName: { type: 'string' },
          environment: { type: 'string', enum: ['dev', 'staging', 'production'] },
          port: { type: 'integer' },
          outputPath: { type: 'string' },
        },
      },
      output: {
        properties: {
          configPath: { type: 'string' },
        },
      },
    },
    async handler(ctx) {
      const { serviceName, environment, port } = ctx.input;
      const outputPath = ctx.input.outputPath || 'config.json';

      const config = {
        service: serviceName,
        environment: environment,
        port: port,
        generatedAt: new Date().toISOString(),
      };

      const filePath = path.join(ctx.workspacePath, outputPath);
      fs.writeFileSync(filePath, JSON.stringify(config, null, 2));

      ctx.output('configPath', outputPath);
    },
  };
}

module.exports = { createWriteConfigAction };
```

## Key Points

1. **`ctx.workspacePath`** — the scaffolder provides a temporary directory where all files for the new repo are staged. Always join your output paths against this.

2. **`ctx.output(key, value)`** — registers a named output that subsequent template steps can reference via `${{ steps['your-step-id'].output.configPath }}`.

3. **Port type** — `port` comes in as an integer from JSON Schema. Store it directly — do not stringify. Test 4 verifies `typeof content.port === 'number'`.

4. **Default for `outputPath`** — the `||` operator provides the default: `ctx.input.outputPath || 'config.json'`. In a real TypeScript action with Zod, you'd use `.default('config.json')` in the schema.

## Verification

```bash
bash verify.sh
```

**Flag: `KUBE{custom_scaffolder_action_implemented}`**
