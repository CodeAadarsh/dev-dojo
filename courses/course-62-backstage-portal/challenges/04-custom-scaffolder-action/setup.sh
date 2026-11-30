#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/backstage-portal/04-custom-scaffolder-action"
mkdir -p "$WORK_DIR/src/actions"

echo "==> Setting up: Custom Scaffolder Action"

# package.json — no external dependencies, pure Node.js
cat > "$WORK_DIR/package.json" << 'JSON'
{
  "name": "backstage-dojo-custom-action",
  "version": "1.0.0",
  "description": "Kube-Dojo: Custom Scaffolder Action challenge",
  "main": "src/actions/writeConfig.js",
  "scripts": {
    "test": "node src/test-harness.js"
  }
}
JSON

# The stub action — learner fills in the TODO sections
cat > "$WORK_DIR/src/actions/writeConfig.js" << 'JS'
'use strict';

const fs = require('fs');
const path = require('path');

/**
 * Custom Backstage Scaffolder Action: acme:write-config
 *
 * Writes a JSON configuration file to the scaffolder workspace.
 *
 * Input schema:
 *   serviceName  (string, required)  — name of the service
 *   environment  (string, required)  — one of: dev, staging, production
 *   port         (integer, required) — service port number
 *   outputPath   (string, optional)  — filename to write, defaults to 'config.json'
 *
 * Output:
 *   configPath   (string)            — the path that was written (relative to workspace)
 */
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
      // TODO: Read input values from ctx.input
      // Hint: const { serviceName, environment, port } = ctx.input;
      // Hint: const outputPath = ctx.input.outputPath || 'config.json';

      // TODO: Build the config object
      // It must have: service, environment, port, generatedAt (ISO timestamp)

      // TODO: Write the config file to ctx.workspacePath + '/' + outputPath
      // Hint: use fs.writeFileSync with JSON.stringify(config, null, 2)

      // TODO: Set the output
      // Hint: ctx.output('configPath', outputPath);

      throw new Error('Action not implemented — complete the TODO sections');
    },
  };
}

module.exports = { createWriteConfigAction };
JS

# The test harness — do not modify
cat > "$WORK_DIR/src/test-harness.js" << 'JS'
'use strict';

const fs = require('fs');
const os = require('os');
const path = require('path');
const { createWriteConfigAction } = require('./actions/writeConfig');

let passed = 0;
let failed = 0;

function assert(condition, message) {
  if (!condition) {
    console.error(`  FAIL: ${message}`);
    failed++;
  } else {
    console.log(`  PASS: ${message}`);
    passed++;
  }
}

async function runTest(name, fn) {
  console.log(`\nTest: ${name}`);
  try {
    await fn();
  } catch (err) {
    console.error(`  ERROR: ${err.message}`);
    failed++;
  }
}

async function main() {
  console.log('==> Running custom action test harness\n');

  const action = createWriteConfigAction();

  // Test 1: action has correct id
  await runTest('Action has correct id', async () => {
    assert(action.id === 'acme:write-config', `id must be 'acme:write-config', got '${action.id}'`);
  });

  // Test 2: basic invocation writes a file
  await runTest('Writes config.json with correct content', async () => {
    const workspacePath = fs.mkdtempSync(path.join(os.tmpdir(), 'dojo-'));
    const outputs = {};
    const ctx = {
      input: { serviceName: 'my-service', environment: 'production', port: 8080 },
      workspacePath,
      output: (key, value) => { outputs[key] = value; },
      logger: { info: () => {} },
    };

    await action.handler(ctx);

    const filePath = path.join(workspacePath, 'config.json');
    assert(fs.existsSync(filePath), 'config.json was created in workspacePath');

    const content = JSON.parse(fs.readFileSync(filePath, 'utf8'));
    assert(content.service === 'my-service', `service must be 'my-service', got '${content.service}'`);
    assert(content.environment === 'production', `environment must be 'production', got '${content.environment}'`);
    assert(content.port === 8080, `port must be 8080, got ${content.port}`);
    assert(typeof content.generatedAt === 'string', 'generatedAt must be a string');
    assert(!isNaN(Date.parse(content.generatedAt)), `generatedAt must be a valid ISO timestamp, got '${content.generatedAt}'`);

    assert(outputs.configPath === 'config.json', `output configPath must be 'config.json', got '${outputs.configPath}'`);

    fs.rmSync(workspacePath, { recursive: true });
  });

  // Test 3: custom outputPath
  await runTest('Respects custom outputPath', async () => {
    const workspacePath = fs.mkdtempSync(path.join(os.tmpdir(), 'dojo-'));
    const outputs = {};
    const ctx = {
      input: { serviceName: 'api-gateway', environment: 'staging', port: 3000, outputPath: 'gateway-config.json' },
      workspacePath,
      output: (key, value) => { outputs[key] = value; },
      logger: { info: () => {} },
    };

    await action.handler(ctx);

    const filePath = path.join(workspacePath, 'gateway-config.json');
    assert(fs.existsSync(filePath), 'gateway-config.json was created');
    assert(outputs.configPath === 'gateway-config.json', `output configPath must be 'gateway-config.json', got '${outputs.configPath}'`);

    fs.rmSync(workspacePath, { recursive: true });
  });

  // Test 4: port is a number in the JSON output (not a string)
  await runTest('Port is stored as a number, not a string', async () => {
    const workspacePath = fs.mkdtempSync(path.join(os.tmpdir(), 'dojo-'));
    const ctx = {
      input: { serviceName: 'worker', environment: 'dev', port: 9090 },
      workspacePath,
      output: () => {},
      logger: { info: () => {} },
    };

    await action.handler(ctx);

    const content = JSON.parse(fs.readFileSync(path.join(workspacePath, 'config.json'), 'utf8'));
    assert(typeof content.port === 'number', `port must be a number in JSON, got type '${typeof content.port}'`);

    fs.rmSync(workspacePath, { recursive: true });
  });

  console.log(`\n==> Results: ${passed} passed, ${failed} failed`);
  if (failed > 0) {
    process.exit(1);
  }
}

main().catch(err => {
  console.error('Unexpected error:', err);
  process.exit(1);
});
JS

echo ""
echo "==> Setup complete."
echo ""
echo "    Work directory: $WORK_DIR"
echo ""
echo "    1. Edit: $WORK_DIR/src/actions/writeConfig.js"
echo "    2. Implement the handler (fill in the TODO sections)"
echo "    3. Run: bash verify.sh"
