# RBAC & Authentication — Sign-In, Permissions, and Identity

> **Module 06 · Course 62** — Out of the box, Backstage is unauthenticated. Any engineer can read, edit, and delete any entity. This module covers the full auth and permissions stack: wiring GitHub or OIDC as a sign-in provider, understanding the Backstage identity model, using the permission framework to restrict what authenticated users can do, and writing a custom `PermissionPolicy` that enforces ownership-based access control.

---

## The Backstage Identity Model

Every authenticated user in Backstage has an identity with two parts:

1. **User entity ref** — `user:default/alice` — links to a `User` entity in the catalog
2. **Ownership claims** — `['user:default/alice', 'group:default/platform-team', 'group:default/engineering']` — the full set of entities the user "owns" (themselves + all groups they're a member of, recursively)

The identity is carried in the Backstage Token — a signed JWT created by the auth backend:

```json
{
  "sub": "user:default/alice",
  "ent": ["user:default/alice", "group:default/platform-team", "group:default/engineering"],
  "aud": "backstage",
  "iss": "https://backstage.example.com",
  "iat": 1700000000,
  "exp": 1700003600
}
```

---

## Authentication Providers

### GitHub OAuth

```typescript
// packages/app/src/App.tsx
import { SignInPage } from '@backstage/core-components';
import { githubAuthApiRef } from '@backstage/core-app-api';

const app = createApp({
  // ...
  components: {
    SignInPage: props => (
      <SignInPage
        {...props}
        providers={['guest', {
          id: 'github-auth-provider',
          title: 'GitHub',
          message: 'Sign in using GitHub',
          apiRef: githubAuthApiRef,
        }]}
      />
    ),
  },
});
```

Backend config:

```yaml
# app-config.yaml
auth:
  environment: production
  session:
    secret: ${SESSION_SECRET}
  providers:
    github:
      production:
        clientId: ${GITHUB_CLIENT_ID}
        clientSecret: ${GITHUB_CLIENT_SECRET}
        # Optional: restrict to org members
        signIn:
          resolvers:
            - resolver: usernameMatchingUserEntityName
            # or:
            - resolver: emailMatchingUserEntityProfileEmail
```

Backend module:

```typescript
// packages/backend/src/index.ts
backend.add(import('@backstage/plugin-auth-backend'));
backend.add(import('@backstage/plugin-auth-backend-module-github-provider'));
```

### OIDC (Okta, Auth0, Keycloak, Google)

```yaml
auth:
  providers:
    oidc:
      production:
        metadataUrl: https://my-okta-org.okta.com/.well-known/openid-configuration
        clientId: ${OIDC_CLIENT_ID}
        clientSecret: ${OIDC_CLIENT_SECRET}
        scope: 'openid profile email groups'
        signIn:
          resolvers:
            - resolver: emailMatchingUserEntityProfileEmail
```

```typescript
import { oidcAuthApiRef } from '@backstage/plugin-auth-oidc';

providers={[{
  id: 'oidc-auth-provider',
  title: 'Company SSO',
  message: 'Sign in using Okta',
  apiRef: oidcAuthApiRef,
}]}
```

### Sign-In Resolvers

A resolver maps the IdP's identity to a Backstage user entity:

```typescript
// Built-in resolvers:
// 'usernameMatchingUserEntityName'   — matches GitHub username to User.metadata.name
// 'emailMatchingUserEntityProfileEmail' — matches email to User.spec.profile.email
// 'emailLocalPartMatchingUserEntityName' — 'alice' from 'alice@example.com'

// Custom resolver:
import { createSignInResolverFactory } from '@backstage/plugin-auth-node';

export const customResolver = createSignInResolverFactory({
  create() {
    return async (info, ctx) => {
      const { profile } = info;
      
      // Look up user entity by GitHub login
      const userEntity = await ctx.findCatalogUser({
        annotations: {
          'github.com/user-login': info.result.fullProfile.username,
        },
      });
      
      if (!userEntity) {
        throw new Error(`No catalog user found for GitHub login: ${info.result.fullProfile.username}`);
      }
      
      return ctx.signInWithCatalogUser(userEntity);
    };
  },
});
```

---

## Guest Access

For development or low-security portals, enable guest access — users can sign in without credentials:

```typescript
providers={['guest']}
```

Restrict guest sign-in to development only:

```yaml
auth:
  providers:
    guest:
      dangerouslyAllowOutsideDevelopment: false
```

---

## The Permission Framework

The permission framework controls what authenticated users can do. It has three layers:

```
1. PermissionPolicy   ← your TypeScript class (the brain)
2. Permission Rules   ← conditions (isOwner, isInNamespace, hasAnnotation…)
3. PermissionClient   ← frontend/backend asks "can user X do action Y on resource Z?"
```

### Defining a Permission

A permission is a typed descriptor of an action:

```typescript
// In the catalog plugin (built-in example):
export const catalogEntityDeletePermission = createPermission({
  name: 'catalog.entity.delete',
  attributes: { action: 'delete' },
  resourceType: RESOURCE_TYPE_CATALOG_ENTITY,
});

export const catalogEntityReadPermission = createPermission({
  name: 'catalog.entity.read',
  attributes: { action: 'read' },
  resourceType: RESOURCE_TYPE_CATALOG_ENTITY,
});
```

### Writing a PermissionPolicy

The policy is called for every authorization check. It returns `ALLOW`, `DENY`, or `CONDITIONAL`:

```typescript
import {
  BackstageIdentityResponse,
  BackstageNonceApi,
} from '@backstage/plugin-auth-node';
import {
  AuthorizeResult,
  PolicyDecision,
  isPermission,
  isResourcePermission,
} from '@backstage/plugin-permission-common';
import {
  PermissionPolicy,
  PolicyQuery,
  PolicyQueryUser,
} from '@backstage/plugin-permission-node';
import {
  catalogConditions,
  createCatalogConditionalDecision,
} from '@backstage/plugin-catalog-backend/alpha';
import {
  catalogEntityDeletePermission,
  catalogEntityCreatePermission,
} from '@backstage/plugin-catalog-common/alpha';

export class MyPermissionPolicy implements PermissionPolicy {
  async handle(
    request: PolicyQuery,
    user?: PolicyQueryUser,
  ): Promise<PolicyDecision> {
    // 1. Everyone can read the catalog
    if (isPermission(request.permission, catalogEntityReadPermission)) {
      return { result: AuthorizeResult.ALLOW };
    }
    
    // 2. Only authenticated users can create entities
    if (isPermission(request.permission, catalogEntityCreatePermission)) {
      if (!user) {
        return { result: AuthorizeResult.DENY };
      }
      return { result: AuthorizeResult.ALLOW };
    }
    
    // 3. Deletion is CONDITIONAL — only allowed if the user owns the entity
    if (isPermission(request.permission, catalogEntityDeletePermission)) {
      if (!user) {
        return { result: AuthorizeResult.DENY };
      }
      
      return createCatalogConditionalDecision(
        request.permission,
        catalogConditions.isEntityOwner({
          claims: user.info.ownershipEntityRefs,
        }),
      );
    }
    
    // 4. Default: allow everything else
    return { result: AuthorizeResult.ALLOW };
  }
}
```

### Registering the Policy

```typescript
// plugins/permission-backend-module-my-policy/src/module.ts
import { policyExtensionPoint } from '@backstage/plugin-permission-node/alpha';
import { createBackendModule } from '@backstage/backend-plugin-api';
import { MyPermissionPolicy } from './MyPermissionPolicy';

export const permissionModuleMyPolicy = createBackendModule({
  pluginId: 'permission',
  moduleId: 'my-policy',
  register(env) {
    env.registerInit({
      deps: {
        policy: policyExtensionPoint,
      },
      async init({ policy }) {
        policy.setPolicy(new MyPermissionPolicy());
      },
    });
  },
});
```

```typescript
// packages/backend/src/index.ts
backend.add(import('@backstage/plugin-permission-backend/alpha'));
backend.add(import('../plugins/permission-backend-module-my-policy/src/module'));
```

---

## Catalog Conditions

Catalog conditions are pre-built permission conditions for the catalog:

```typescript
import { catalogConditions } from '@backstage/plugin-catalog-backend/alpha';

// Allow if the user is the owner
catalogConditions.isEntityOwner({
  claims: user.info.ownershipEntityRefs,
})

// Allow only entities in a specific namespace
catalogConditions.isInNamespace({ namespace: 'default' })

// Allow only entities with a specific annotation
catalogConditions.hasAnnotation({ annotation: 'my-company.com/public' })

// Combine with allOf / anyOf
import { allOf, anyOf, not } from '@backstage/plugin-permission-common';

allOf([
  catalogConditions.isEntityOwner({ claims: user.info.ownershipEntityRefs }),
  catalogConditions.isInNamespace({ namespace: 'default' }),
])
```

---

## Checking Permissions in a Custom Backend Plugin

```typescript
import { coreServices } from '@backstage/backend-plugin-api';
import { AuthorizeResult } from '@backstage/plugin-permission-common';

// In your router.ts, inject the permissions service
const { permissions } = deps;

router.delete('/my-resource/:id', async (req, res) => {
  const credentials = await httpAuth.credentials(req);
  
  const decision = (await permissions.authorize(
    [{ permission: myResourceDeletePermission, resourceRef: `my-plugin:resource:${req.params.id}` }],
    { credentials },
  ))[0];
  
  if (decision.result !== AuthorizeResult.ALLOW) {
    res.status(403).json({ error: 'Not authorized to delete this resource' });
    return;
  }
  
  await db('resources').where({ id: req.params.id }).delete();
  res.status(204).send();
});
```

---

## Checking Permissions in the Frontend

```typescript
import { usePermission } from '@backstage/plugin-permission-react';
import { catalogEntityDeletePermission } from '@backstage/plugin-catalog-common/alpha';
import { stringifyEntityRef } from '@backstage/catalog-model';

function DeleteEntityButton({ entity }: { entity: Entity }) {
  const { loading, allowed } = usePermission({
    permission: catalogEntityDeletePermission,
    resourceRef: stringifyEntityRef(entity),
  });
  
  if (loading) return null;
  if (!allowed) return null;
  
  return (
    <Button
      color="secondary"
      onClick={() => handleDelete(entity)}
    >
      Delete
    </Button>
  );
}
```

---

## Service-to-Service Authentication

Backend plugins call each other using the backend token system — not user tokens:

```typescript
import { coreServices } from '@backstage/backend-plugin-api';

// In a backend plugin:
const catalogClient = new CatalogClient({
  discoveryApi: discoveryService,
  fetchApi: httpAuthService,  // uses internal service credentials
});

// The token is a short-lived service identity token, not a user token
const { token } = await auth.getPluginRequestToken({
  onBehalfOf: await auth.getOwnServiceCredentials(),
  targetPluginId: 'catalog',
});
```

---

## Backstage Token Verification in a Custom Backend

If you're calling a Backstage backend endpoint from an external system:

```typescript
router.get('/webhook', async (req, res) => {
  // Verify the Backstage user token
  const credentials = await httpAuth.credentials(req, { allow: ['user'] });
  const { userEntityRef } = await auth.getUserPrincipal(credentials);
  
  // Now userEntityRef is 'user:default/alice'
  // Check ownership etc.
});
```

---

## Checkpoint

1. What are the two parts of a Backstage user identity? What is the difference between `sub` and `ent` in the token?
2. What does a "sign-in resolver" do? Why do you need one?
3. What are the three possible return values from a `PermissionPolicy.handle()` call?
4. What is `createCatalogConditionalDecision` and when would you use `CONDITIONAL` instead of `ALLOW` or `DENY`?
5. Write the permission policy snippet that allows users to delete an entity only if they own it.
6. What is `usePermission` in the frontend? How does it interact with the backend permission framework?
7. What service do you inject in a backend plugin to authorize requests? What method do you call?
8. What is the difference between a user token and a service identity token in the Backstage backend auth system?

➡ Next: **Golden Paths & IDP** — using everything we've built to drive platform adoption at scale.
