# Solution: Unary Interceptor — Bearer Token Auth

## The Implementation

```go
// auth.go
package authsvc05

import (
	"context"
	"strings"

	"google.golang.org/grpc"
	"google.golang.org/grpc/codes"
	"google.golang.org/grpc/metadata"
	"google.golang.org/grpc/status"
)

const ValidToken = "dojo-secret-token"

func AuthInterceptor() grpc.UnaryServerInterceptor {
	return func(ctx context.Context, req any, info *grpc.UnaryServerInfo, handler grpc.UnaryHandler) (any, error) {
		md, ok := metadata.FromIncomingContext(ctx)
		if !ok {
			return nil, status.Error(codes.Unauthenticated, "missing authorization header")
		}

		values := md["authorization"]
		if len(values) == 0 || values[0] == "" {
			return nil, status.Error(codes.Unauthenticated, "missing authorization header")
		}

		parts := strings.SplitN(values[0], " ", 2)
		if len(parts) != 2 || parts[0] != "Bearer" || parts[1] != ValidToken {
			return nil, status.Error(codes.Unauthenticated, "invalid or missing bearer token")
		}

		return handler(ctx, req)
	}
}
```

## Why each piece is correct

**`metadata.FromIncomingContext(ctx)`**: Extracts the gRPC metadata map from the incoming request context. This is the Go equivalent of HTTP request headers. The `ok` return indicates whether metadata was attached at all (it always is for valid gRPC calls, but defensive coding is correct).

**`md["authorization"]` (lowercase)**: gRPC normalizes all metadata keys to lowercase before they enter the server. Even if the client sent `Authorization: Bearer token`, the key arrives as `authorization`. Using the wrong case is a common bug.

**`strings.SplitN(values[0], " ", 2)`**: The `N=2` limit means we split at most once. A token like `"Bearer foo bar"` becomes `["Bearer", "foo bar"]` — the full token is in `parts[1]`. Without the limit, `"Bearer foo bar"` would split into `["Bearer", "foo", "bar"]` and `parts[1]` would be `"foo"`, failing the check.

**`return handler(ctx, req)`**: The interceptor returns the handler's return values directly. The first return value is `any` (the response proto), the second is the error. This ensures the interceptor is transparent to the caller when auth succeeds.

## Chaining multiple interceptors

```go
import "google.golang.org/grpc"

srv := grpc.NewServer(
    grpc.ChainUnaryInterceptor(
        AuthInterceptor(),     // runs first: reject unauthenticated
        LoggingInterceptor(),  // runs second: log method + duration
        MetricsInterceptor(),  // runs third: record RPC metrics
    ),
)
```

Order matters: auth first so logging doesn't record unauthenticated calls.

## Production hardening

For production, extract the token validation into a separate function and use constant-time comparison to prevent timing attacks:

```go
import "crypto/subtle"

func isValidToken(provided string) bool {
    return subtle.ConstantTimeCompare([]byte(provided), []byte(ValidToken)) == 1
}
```

`subtle.ConstantTimeCompare` takes the same time regardless of where the strings differ, preventing an attacker from using timing to discover the token character by character.
