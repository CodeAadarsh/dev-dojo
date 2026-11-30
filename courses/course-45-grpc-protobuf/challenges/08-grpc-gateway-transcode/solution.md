# Solution: gRPC-Gateway REST Transcoding

## The Implementation

```go
// gateway.go
package items08

import (
	"context"
	"net/http"

	"github.com/grpc-ecosystem/grpc-gateway/v2/runtime"
	"google.golang.org/grpc"
	"google.golang.org/grpc/credentials/insecure"
)

func StartGateway(ctx context.Context, httpAddr, grpcAddr string) error {
	mux := runtime.NewServeMux()
	opts := []grpc.DialOption{
		grpc.WithTransportCredentials(insecure.NewCredentials()),
	}

	if err := RegisterItemServiceHandlerFromEndpoint(ctx, mux, grpcAddr, opts); err != nil {
		return err
	}

	srv := &http.Server{
		Addr:    httpAddr,
		Handler: mux,
	}

	// Shut down when ctx is cancelled
	go func() {
		<-ctx.Done()
		srv.Shutdown(context.Background())
	}()

	return srv.ListenAndServe()
}
```

## Why each piece is correct

**`runtime.NewServeMux()`**: Creates a grpc-gateway ServeMux. This is an `http.Handler` that knows how to route HTTP requests to gRPC calls based on the annotations in the proto. It handles JSON ↔ protobuf serialization, path variable extraction, and query parameter mapping automatically.

**`RegisterItemServiceHandlerFromEndpoint`**: The generated function that connects the ServeMux to the gRPC server. It dials `grpcAddr` using the provided options and registers handlers for all annotated RPCs. Under the hood, it creates a gRPC client connection and registers reverse-proxy handlers.

**`grpc.WithTransportCredentials(insecure.NewCredentials())`**: The gateway connects to the gRPC server over cleartext (no TLS). In production with an Istio service mesh, this is correct — the sidecar handles mTLS transparently. For direct connections with TLS, use the appropriate credentials.

**`srv.Shutdown` on context cancellation**: When the test cleanup cancels the context, the HTTP server shuts down gracefully. Without this, the server would keep the port bound after the test, causing port conflicts in subsequent test runs.

**Return `srv.ListenAndServe()`**: Returns `http.ErrServerClosed` when `Shutdown()` is called (graceful shutdown). The caller can distinguish this from real errors with `errors.Is(err, http.ErrServerClosed)`.

## The Generated Gateway Code

The generated `items.pb.gw.go` file contains handlers like:

```go
// Generated pattern for GetItem:
pattern_ItemService_GetItem_0 = runtime.MustPattern(
    runtime.NewPattern(1, []int{2, 0, 2, 1, 1, 0, 4, 1, 5, 2}, []string{"v1", "items", "id"}, ""))

func request_ItemService_GetItem_0(ctx context.Context, marshaler runtime.Marshaler, client ItemServiceClient, req *http.Request, pathParams map[string]string) (proto.Message, runtime.ServerMetadata, error) {
    var protoReq GetItemRequest
    var metadata runtime.ServerMetadata
    var (
        val string
        ok  bool
        err error
        _   = err
    )
    val, ok = pathParams["id"]
    if !ok {
        return nil, metadata, status.Errorf(codes.InvalidArgument, "missing parameter %s", "id")
    }
    protoReq.Id, err = runtime.String(val)
    if err != nil {
        return nil, metadata, status.Errorf(codes.InvalidArgument, "type mismatch...")
    }
    msg, err := client.GetItem(ctx, &protoReq, grpc.Header(&metadata.HeaderMD), grpc.Trailer(&metadata.TrailerMD))
    return msg, metadata, err
}
```

The gateway extracts path variables, constructs the proto request, calls the gRPC client, and serializes the response to JSON. All of this is generated from the `google.api.http` annotation.

## Running the verifier

```bash
bash courses/course-45-grpc-protobuf/challenges/08-grpc-gateway-transcode/verify.sh
```

## Testing manually with curl

```bash
# After starting the servers:
curl -s http://localhost:8092/v1/items/item-1 | python3 -m json.tool
# Output: {"id": "item-1", "name": "Widget", "qty": 42}

curl -s http://localhost:8092/v1/items | python3 -m json.tool
# Output: {"items": [...]}

curl -s http://localhost:8092/v1/items/nonexistent | python3 -m json.tool
# Output: {"code": 5, "message": "item \"nonexistent\" not found"}
# HTTP status: 404
```
