# Interceptor Auth: Bearer Token Enforcement

A security review finding:

> *"The gRPC service has no authentication. Any service in the cluster can call it.
> We need a bearer token check on every inbound RPC — but not duplicated in every
> handler. Add a server-side interceptor."*

gRPC interceptors are the middleware layer. A `UnaryServerInterceptor` wraps every unary RPC:
it runs before the handler (pre-processing: auth, rate limiting, logging, tracing) and after
the handler returns (post-processing: metrics, cleanup). The interceptor chain is composable
and testable independent of business logic.

---

## Context

```
~/.kube-dojo-work/course-45/05-interceptor-auth/
├── go.mod
├── greeter.proto           ← GreeterService with SayHello RPC
├── greeter.pb.go           ← generated
├── greeter_grpc.pb.go      ← generated
├── auth.go                 ← YOUR FILE: implement AuthInterceptor()
├── server.go               ← PROVIDED: GreeterServer implementation
└── auth_test.go            ← visible smoke tests
```

```bash
bash courses/course-45-grpc-protobuf/challenges/05-interceptor-auth/setup.sh
```

---

## The Interceptor Signature

```go
type UnaryServerInterceptor func(
    ctx     context.Context,
    req     any,
    info    *grpc.UnaryServerInfo,
    handler grpc.UnaryHandler,
) (any, error)
```

- `ctx`: incoming request context (contains metadata, deadline, cancellation)
- `req`: the decoded request message (type `any`; cast if needed)
- `info`: RPC metadata (`info.FullMethod` = "/greeter.v1.GreeterService/SayHello")
- `handler`: the actual RPC handler; call it to continue the chain

The interceptor is registered at server creation:
```go
srv := grpc.NewServer(grpc.UnaryInterceptor(auth.AuthInterceptor()))
```

---

## Mission

Implement `AuthInterceptor()` in `auth.go`:

| Condition | Required behavior |
|-----------|-------------------|
| No `authorization` key in metadata | Return `codes.Unauthenticated` |
| Value present but not `"Bearer <token>"` format | Return `codes.Unauthenticated` |
| Token doesn't match `ValidToken` (`"dojo-secret-token"`) | Return `codes.Unauthenticated` |
| Valid token | Call `handler(ctx, req)`, return its result unchanged |

**Extracting metadata:**
```go
import "google.golang.org/grpc/metadata"

md, ok := metadata.FromIncomingContext(ctx)
// md["authorization"] is a []string (gRPC headers can be repeated)
```

**Parsing the authorization value:**
```go
import "strings"

parts := strings.SplitN(value, " ", 2)
// parts[0] should be "Bearer", parts[1] should be the token
```

---

## What `verify.sh` Checks

1. No `authorization` header → `UNAUTHENTICATED`
2. `Authorization: Bearer wrong-token` → `UNAUTHENTICATED`
3. `Authorization: dojo-secret-token` (no "Bearer " prefix) → `UNAUTHENTICATED`
4. `Authorization: Bearer ` (empty token) → `UNAUTHENTICATED`
5. `Authorization: Bearer dojo-secret-token` → `OK`, greeting = `"Hello, Alice!"`
6. Interceptor does NOT modify the handler's response

```bash
bash courses/course-45-grpc-protobuf/challenges/05-interceptor-auth/verify.sh
```

---

## Why Interceptors Over Handler-Level Checks

If you check the token in every handler:
- Every new RPC must remember to add the check
- Tests must mock or satisfy the check in every handler test
- Rotating the token requires changing every handler
- Logging the check result requires separate code per handler

With an interceptor:
- One place: add the interceptor to the server once
- Tests for the interceptor are separate from handler tests
- New RPCs are automatically protected
- The interceptor can log, trace, and reject before the handler allocates anything

The grpc interceptor chain (`grpc.ChainUnaryInterceptor`) composes multiple interceptors
in order: `auth → logging → rate-limit → handler`. Each interceptor calls `handler(ctx, req)`
to continue the chain, or returns an error to short-circuit it.
