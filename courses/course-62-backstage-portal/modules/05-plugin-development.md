# Plugin Development — Frontend React Plugins and Backend Express Plugins

> **Module 05 · Course 62** — Backstage's real power is extensibility: every catalog page tab, every sidebar link, every backend endpoint is a plugin. This module walks through building a complete plugin from scratch — frontend React component with routing and API calls, backend Express router with database access, the API extension points that connect them, and the proxy plugin for forwarding requests to external services.

---

## Frontend Plugin from Scratch

A frontend plugin is a TypeScript package in the `plugins/` directory:

```
plugins/
  my-plugin/
    package.json
    src/
      index.ts            # public API
      plugin.ts           # plugin definition
      components/
        MyPage/
          MyPage.tsx
          MyPage.test.tsx
          index.ts
        MyWidget/
          MyWidget.tsx
          index.ts
      api/
        MyApiClient.ts
        MyApiRef.ts
        index.ts
      hooks/
        useMyData.ts
```

### package.json

```json
{
  "name": "@internal/plugin-my-plugin",
  "version": "0.1.0",
  "main": "src/index.ts",
  "types": "src/index.ts",
  "scripts": {
    "start": "backstage-cli package start",
    "build": "backstage-cli package build",
    "lint": "backstage-cli package lint",
    "test": "backstage-cli package test"
  },
  "peerDependencies": {
    "react": "^18.0.0"
  },
  "dependencies": {
    "@backstage/core-components": "^0.14.0",
    "@backstage/core-plugin-api": "^1.9.0",
    "@backstage/plugin-catalog-react": "^1.11.0"
  },
  "devDependencies": {
    "@backstage/cli": "^0.26.0",
    "@backstage/test-utils": "^1.5.0"
  }
}
```

### plugin.ts

```typescript
import { createPlugin, createRouteRef } from '@backstage/core-plugin-api';
import { myApiRef, MyApiClient } from './api';
import { discoveryApiRef, fetchApiRef } from '@backstage/core-plugin-api';

export const rootRouteRef = createRouteRef({
  id: 'my-plugin',
});

export const myPlugin = createPlugin({
  id: 'my-plugin',
  apis: [
    // Register the API implementation for this plugin
    createApiFactory({
      api: myApiRef,
      deps: {
        discoveryApi: discoveryApiRef,
        fetchApi: fetchApiRef,
      },
      factory: ({ discoveryApi, fetchApi }) =>
        new MyApiClient({ discoveryApi, fetchApi }),
    }),
  ],
  routes: {
    root: rootRouteRef,
  },
});
```

### API Reference and Client

```typescript
// api/MyApiRef.ts
import { createApiRef } from '@backstage/core-plugin-api';

export interface ServiceMetrics {
  serviceName: string;
  errorRate: number;
  p99Latency: number;
  requestsPerSecond: number;
}

export interface MyApi {
  getServiceMetrics(namespace: string, name: string): Promise<ServiceMetrics>;
}

export const myApiRef = createApiRef<MyApi>({
  id: 'plugin.my-plugin.service',
});
```

```typescript
// api/MyApiClient.ts
import { DiscoveryApi, FetchApi } from '@backstage/core-plugin-api';
import { MyApi, ServiceMetrics } from './MyApiRef';

export class MyApiClient implements MyApi {
  private readonly discoveryApi: DiscoveryApi;
  private readonly fetchApi: FetchApi;

  constructor(options: { discoveryApi: DiscoveryApi; fetchApi: FetchApi }) {
    this.discoveryApi = options.discoveryApi;
    this.fetchApi = options.fetchApi;
  }

  async getServiceMetrics(namespace: string, name: string): Promise<ServiceMetrics> {
    // discoveryApi resolves the backend plugin URL dynamically
    const baseUrl = await this.discoveryApi.getBaseUrl('my-plugin');
    const response = await this.fetchApi.fetch(
      `${baseUrl}/metrics/${namespace}/${name}`,
    );
    if (!response.ok) {
      throw new Error(`Failed to fetch metrics: ${response.statusText}`);
    }
    return response.json();
  }
}
```

### React Component

```typescript
// components/MyPage/MyPage.tsx
import React, { useEffect, useState } from 'react';
import { useApi } from '@backstage/core-plugin-api';
import { useEntity } from '@backstage/plugin-catalog-react';
import {
  InfoCard,
  Progress,
  ResponseErrorPanel,
} from '@backstage/core-components';
import { myApiRef, ServiceMetrics } from '../../api';

export function MyPage() {
  const { entity } = useEntity();
  const myApi = useApi(myApiRef);
  const [metrics, setMetrics] = useState<ServiceMetrics | undefined>();
  const [error, setError] = useState<Error | undefined>();
  const [loading, setLoading] = useState(true);

  const namespace = entity.metadata.namespace ?? 'default';
  const name = entity.metadata.name;

  useEffect(() => {
    myApi
      .getServiceMetrics(namespace, name)
      .then(data => {
        setMetrics(data);
        setLoading(false);
      })
      .catch(err => {
        setError(err);
        setLoading(false);
      });
  }, [myApi, namespace, name]);

  if (loading) return <Progress />;
  if (error) return <ResponseErrorPanel error={error} />;

  return (
    <InfoCard title="Service Metrics">
      <dl>
        <dt>Error Rate</dt>
        <dd>{(metrics!.errorRate * 100).toFixed(2)}%</dd>
        <dt>P99 Latency</dt>
        <dd>{metrics!.p99Latency}ms</dd>
        <dt>Requests/sec</dt>
        <dd>{metrics!.requestsPerSecond}</dd>
      </dl>
    </InfoCard>
  );
}
```

### Registering the Route in the App

```typescript
// packages/app/src/App.tsx
import { MyPluginPage } from '@internal/plugin-my-plugin';

// In the EntityPage component
import { isKind } from '@backstage/plugin-catalog';

<EntityLayout.Route path="/metrics" title="Metrics">
  <MyPage />
</EntityLayout.Route>
```

---

## Backend Plugin from Scratch

```
plugins/
  my-plugin-backend/
    package.json
    src/
      index.ts
      plugin.ts       # new backend system export
      router.ts       # express router logic
      database/
        tables.ts
```

### New Backend System Plugin

```typescript
// src/plugin.ts
import {
  coreServices,
  createBackendPlugin,
} from '@backstage/backend-plugin-api';
import { createRouter } from './router';

export const myPlugin = createBackendPlugin({
  pluginId: 'my-plugin',
  register(env) {
    env.registerInit({
      deps: {
        logger: coreServices.logger,
        database: coreServices.database,
        httpRouter: coreServices.httpRouter,
        discovery: coreServices.discovery,
        auth: coreServices.auth,
      },
      async init({ logger, database, httpRouter }) {
        const router = await createRouter({ logger, database });
        httpRouter.use(router);
        httpRouter.addAuthPolicy({
          path: '/health',
          allow: 'unauthenticated',
        });
      },
    });
  },
});
```

### Express Router

```typescript
// src/router.ts
import express, { Router } from 'express';
import { LoggerService, DatabaseService } from '@backstage/backend-plugin-api';

export async function createRouter(options: {
  logger: LoggerService;
  database: DatabaseService;
}): Promise<Router> {
  const { logger, database } = options;
  
  // Run migrations
  const client = await database.getClient();
  await client.migrate.latest({
    directory: `${__dirname}/migrations`,
  });
  
  const router = express.Router();
  
  router.get('/health', (_, res) => {
    res.json({ status: 'ok' });
  });
  
  router.get('/metrics/:namespace/:name', async (req, res) => {
    const { namespace, name } = req.params;
    logger.info(`Fetching metrics for ${namespace}/${name}`);
    
    // Query your data source
    const rows = await client('service_metrics')
      .where({ namespace, name })
      .orderBy('recorded_at', 'desc')
      .limit(1);
    
    if (rows.length === 0) {
      res.status(404).json({ error: 'No metrics found' });
      return;
    }
    
    res.json(rows[0]);
  });
  
  router.post('/metrics', express.json(), async (req, res) => {
    const { namespace, name, errorRate, p99Latency, requestsPerSecond } = req.body;
    
    await client('service_metrics').insert({
      namespace,
      name,
      error_rate: errorRate,
      p99_latency: p99Latency,
      requests_per_second: requestsPerSecond,
      recorded_at: new Date().toISOString(),
    });
    
    res.status(201).json({ status: 'recorded' });
  });
  
  return router;
}
```

### Discovery — How the Frontend Finds the Backend

The `DiscoveryApi` on the frontend resolves plugin base URLs:

```typescript
// Frontend: 
const baseUrl = await discoveryApi.getBaseUrl('my-plugin');
// Returns: http://localhost:7007/api/my-plugin  (dev)
// Returns: https://backstage.example.com/api/my-plugin  (prod)
```

The backend registers itself under the plugin ID. The discovery service uses `app-config.yaml`:

```yaml
backend:
  baseUrl: https://backstage.example.com
  discovery:
    endpoints:
      - target: https://backstage.example.com/api/{{pluginId}}
        plugins: [my-plugin, catalog, scaffolder, techdocs]
```

---

## API Extension Points

Extension points allow backend modules to hook into a plugin's internal behaviour without modifying the plugin's code.

### Defining an Extension Point

```typescript
// In the backend plugin:
import { createExtensionPoint } from '@backstage/backend-plugin-api';

export interface MetricsProcessorExtensionPoint {
  addProcessor(processor: MetricsProcessor): void;
}

export const metricsProcessorExtensionPoint =
  createExtensionPoint<MetricsProcessorExtensionPoint>({
    id: 'my-plugin.metrics-processor',
  });
```

### Using an Extension Point in a Module

```typescript
// In a separate module that extends the plugin:
import { createBackendModule } from '@backstage/backend-plugin-api';
import { metricsProcessorExtensionPoint } from '@internal/plugin-my-plugin-backend';

export const myPluginModulePrometheusProcessor = createBackendModule({
  pluginId: 'my-plugin',
  moduleId: 'prometheus-processor',
  register(env) {
    env.registerInit({
      deps: {
        metricsProcessor: metricsProcessorExtensionPoint,
      },
      async init({ metricsProcessor }) {
        metricsProcessor.addProcessor(new PrometheusMetricsProcessor());
      },
    });
  },
});
```

This is the same pattern Backstage uses internally — `catalogProcessingExtensionPoint`, `scaffolderActionsExtensionPoint`, etc.

---

## Proxy Plugin

The proxy plugin lets you route frontend requests to external services without exposing credentials to the browser:

```yaml
# app-config.yaml
proxy:
  '/grafana/api':
    target: 'https://grafana.example.com'
    headers:
      Authorization: 'Bearer ${GRAFANA_API_KEY}'
  
  '/pagerduty':
    target: 'https://api.pagerduty.com'
    pathRewrite:
      '^/api/proxy/pagerduty/?': '/'
    headers:
      Authorization: 'Token token=${PAGERDUTY_API_KEY}'
      Accept: 'application/vnd.pagerduty+json;version=2'
  
  '/argocd/api':
    target: 'https://argocd.example.com/api'
    changeOrigin: true
    # For self-signed certs in internal services:
    secure: false
    headers:
      Authorization: 'Bearer ${ARGOCD_TOKEN}'
```

Frontend usage:

```typescript
const discoveryApi = useApi(discoveryApiRef);
const baseUrl = await discoveryApi.getBaseUrl('proxy');
const response = await fetch(`${baseUrl}/grafana/api/dashboards/uid/payments`);
```

---

## Entity Cards and Tabs

Plugins extend the entity page via `EntitySwitch` and `EntityLayout`:

```typescript
// packages/app/src/components/catalog/EntityPage.tsx

import { MyMetricsCard } from '@internal/plugin-my-plugin';

// Add to the overview tab as a grid card
const overviewContent = (
  <Grid container spacing={3}>
    <Grid item md={6}>
      <EntityAboutCard variant="gridItem" />
    </Grid>
    <Grid item md={6}>
      <MyMetricsCard />    {/* your plugin's card */}
    </Grid>
  </Grid>
);

// Or add as a full tab
const serviceEntityPage = (
  <EntityLayout>
    <EntityLayout.Route path="/" title="Overview">
      {overviewContent}
    </EntityLayout.Route>
    <EntityLayout.Route path="/metrics" title="Metrics">
      <MyPage />
    </EntityLayout.Route>
  </EntityLayout>
);
```

### isKind and EntitySwitch

Render different content based on entity kind or other predicates:

```typescript
import { EntitySwitch, isKind, isComponentType } from '@backstage/plugin-catalog';

<EntitySwitch>
  <EntitySwitch.Case if={isKind('component')}>
    <ServiceEntityPage />
  </EntitySwitch.Case>
  <EntitySwitch.Case if={isKind('api')}>
    <ApiEntityPage />
  </EntitySwitch.Case>
  <EntitySwitch.Case>
    <DefaultEntityPage />
  </EntitySwitch.Case>
</EntitySwitch>
```

---

## Checkpoint

1. What is the purpose of `createApiRef`? Why use it instead of importing the class directly?
2. What does `discoveryApi.getBaseUrl('my-plugin')` return in production versus development?
3. In the new backend system, what is the relationship between `createBackendPlugin` and `createBackendModule`?
4. What is an extension point? Give an example of a built-in extension point and what it allows modules to do.
5. What does the proxy plugin do and why is it needed? Could you just call the external API directly from the browser?
6. Write the `app-config.yaml` proxy config to forward requests to `https://sonarqube.example.com` with a bearer token from env var `SONAR_TOKEN`.
7. What is `EntityLayout.Route` and how does it differ from a top-level app route?
8. How would you show a custom card ONLY on `Component` entities of type `service`?

➡ Next: **RBAC & Authentication** — wiring GitHub/OIDC sign-in, the permission framework, and resource policies.
