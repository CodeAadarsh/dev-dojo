# Challenge 08 — Golden Path Database XRD: Full Platform API

## Context

This is the capstone challenge. You will build a production-style "Database" platform API from scratch using everything you have learned. `setup.sh` only ensures Crossplane and provider-kubernetes are ready — the XRD, Composition, and claim are entirely yours to create.

## Objectives

Build a complete "Database" golden path that provisions three composed resources:

1. **ConfigMap** `<claim-name>-db-config` — holds DB config (host, port, engine).
2. **Secret** `<claim-name>-db-credentials` — holds the DB credentials (username, password).
3. **ConfigMap** `<claim-name>-db-status` — holds a status record (provisioned: "true").

The XRD must expose the connection details `host`, `port`, and `username` via `connectionSecretKeys`, and the claim must write them to `my-golden-db-conn`.

## XRD Requirements

- Group: `platform.dojo.io`
- Composite kind: `XDatabase`, plural: `xdatabases`
- Claim kind: `Database`, plural: `databases`
- Fields: `spec.engine` (string, default: `postgres`), `spec.storageGB` (integer, default: 10)
- Connection secret keys: `host`, `port`, `username`

## Composition Requirements

Three composed Objects, all in `dojo-crossplane`:

**Object 1: db-config ConfigMap**
- Name: `<claim-name>-db-config`
- data: `engine=<spec.engine>`, `port=5432`, `host=<claim-name>.dojo-crossplane.svc`
- Connection details: `host` from value `<claim-name>.dojo-crossplane.svc`, `port` from value `5432`

**Object 2: db-credentials Secret**
- Name: `<claim-name>-db-credentials`
- type: `Opaque`
- data: `username: ZGJhZG1pbg==` (base64 of `dbadmin`), `password: c2VjcmV0MTIz` (base64 of `secret123`)
- Connection detail: `username` from value `dbadmin`

**Object 3: db-status ConfigMap**
- Name: `<claim-name>-db-status`
- data: `provisioned: "true"`, `engine: <spec.engine>`

## Claim to Submit

```yaml
apiVersion: platform.dojo.io/v1alpha1
kind: Database
metadata:
  name: my-golden-db
  namespace: dojo-crossplane
spec:
  engine: postgres
  storageGB: 20
  writeConnectionSecretToRef:
    name: my-golden-db-conn
```

## What verify.sh checks

1. XRD `xdatabases.platform.dojo.io` is Established.
2. Database claim `my-golden-db` in `dojo-crossplane` is Synced.
3. ConfigMap `my-golden-db-db-config` exists in `dojo-crossplane`.
4. Secret `my-golden-db-db-credentials` exists in `dojo-crossplane`.
5. ConfigMap `my-golden-db-db-status` exists with `data.provisioned=true`.
6. Secret `my-golden-db-conn` (connection secret) exists with keys `host`, `port`, `username`.
