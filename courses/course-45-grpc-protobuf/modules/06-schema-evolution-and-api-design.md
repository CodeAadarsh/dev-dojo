# Schema Evolution and API Design

> At Stripe, the payment API has been backward-compatible since 2011. Fields added, never removed; parameters deprecated over years, never deleted overnight. The discipline that makes this possible is the same one that makes protobuf forward-compatible: a strict contract between field numbers and wire meaning, never broken. When Google published the AIP (API Improvement Proposals) framework internally, the central rule was "field numbers are forever" — a lesson learned from millions of daily API calls that would break silently if that rule were violated.

Schema evolution and API design are where protocol choices become team culture. A poorly designed gRPC API traps you in backward-compat debt; a well-designed one survives years of feature growth without breaking existing clients.

---

## 1. What Makes a Protobuf Change Breaking

A change is **breaking** if an old-compiled client talking to a new server (or vice versa) produces incorrect behavior — wrong data, panics, or errors. Protobuf's design minimizes breaking changes, but several categories remain dangerous.

| Change | Breaking? | Why |
|---|---|---|
| Add a new field (new field number) | No | Old clients ignore unknown fields; new server sees defaults for absent fields |
| Rename a field | No (wire) | Field names are stripped on the wire; only field numbers travel |
| Remove a field WITHOUT `reserved` | Yes (future-breaking) | The field number could be reused for a different type later |
| Renumber a field | Yes | Old clients with field 3 now read garbage from new field 3 |
| Change `int32` to `int64` for the same field number | Yes in some contexts | Wire-compatible for values < 2^31; old int32 readers silently truncate high bits for larger int64 values |
| Change `string` to `bytes` | No (same wire type 2) | Both are length-delimited; decoded differently but won't panic |
| Change `repeated` to singular | Yes | Old clients encoding repeated now send multiple values; new server sees last-wins |
| Remove an enum value | Yes (soft) | Old clients encoding that value produce unknown enum on new server |
| Change a non-`optional` field to `optional` | Proto3 only: may change presence semantics | Use carefully |
| Change a `oneof` member's field number | Yes | Old wire encoding puts the value in the wrong oneof field |

```proto
// OLD — v1
message UserProfile {
  string user_id = 1;
  string display_name = 2;
  int32 score = 3;         // will be removed in v2
}

// SAFE v2 — score removed, field number 3 reserved
message UserProfile {
  string user_id = 1;
  string display_name = 2;
  // score removed — MUST reserve the number to prevent reuse
  reserved 3;
  reserved "score";
  string bio = 4;          // new field — safe
}
```

Skipping `reserved 3` is the most common evolution bug. If a future developer adds `int64 high_score = 3`, old clients that still send the old `int32 score = 3` will have their data silently interpreted as `high_score`.

---

## 2. The `reserved` Keyword

`reserved` applies to both field numbers and field names. Reserve both:

```proto
message Order {
  string order_id = 1;
  // payment_method was removed in v2 — never reuse field 2
  reserved 2;
  reserved "payment_method";
  repeated LineItem items = 3;
  // Fields 10-19 reserved for internal use
  reserved 10 to 19;
}

enum OrderStatus {
  ORDER_STATUS_UNSPECIFIED = 0;
  ORDER_STATUS_PENDING = 1;
  // ORDER_STATUS_LEGACY was removed
  reserved 5;
  reserved "ORDER_STATUS_LEGACY";
  ORDER_STATUS_ACTIVE = 2;
  ORDER_STATUS_COMPLETED = 3;
}
```

---

## 3. `oneof` Evolution

`oneof` is powerful but fragile to evolve:

```proto
// SAFE: adding a new field to an existing oneof
message Response {
  oneof result {
    string text = 1;
    bytes binary = 2;
    // Adding field 3 to the oneof is safe — old clients won't know about it
    JsonPayload json = 3;
  }
}

// DANGEROUS: moving a field into or out of a oneof
message Response {
  // Was: string text = 1 (not in oneof)
  // Now: in oneof — changes presence semantics at the wire level (not strictly)
  // but tools and generated code behave differently. Avoid.
  oneof result {
    string text = 1;
  }
}
```

Adding new variants to a `oneof` is safe. Moving existing fields in or out is not recommended — the wire encoding is compatible but the generated code behavior and presence semantics change in ways that surprise callers.

---

## 4. Google AIP: Resource-Oriented Design

Google's [API Improvement Proposals (aip.dev)](https://aip.dev) define the standard for designing gRPC APIs that are intuitive, consistent, and evolvable. The core principle: **APIs are collections of resources; methods operate on resources**.

```proto
// AIP-compliant resource: each resource has a name field (string, fully qualified)
message Book {
  // The resource name. Format: publishers/{publisher}/books/{book}
  string name = 1;

  string title = 2;
  string author = 3;
  google.protobuf.Timestamp create_time = 4;
  google.protobuf.Timestamp update_time = 5;
}

// AIP-compliant service: standard methods Get, List, Create, Update, Delete
service BookService {
  // AIP-131: Standard Get
  rpc GetBook(GetBookRequest) returns (Book);

  // AIP-132: Standard List
  rpc ListBooks(ListBooksRequest) returns (ListBooksResponse);

  // AIP-133: Standard Create
  rpc CreateBook(CreateBookRequest) returns (Book);

  // AIP-134: Standard Update (uses FieldMask)
  rpc UpdateBook(UpdateBookRequest) returns (Book);

  // AIP-135: Standard Delete (soft or hard)
  rpc DeleteBook(DeleteBookRequest) returns (google.protobuf.Empty);
}

message GetBookRequest {
  string name = 1; // Required. The name of the book. Format: publishers/{publisher}/books/{book}
}

message ListBooksRequest {
  string parent = 1;      // Required: publishers/{publisher}
  int32 page_size = 2;    // Max number of results (0 → server default, usually 20)
  string page_token = 3;  // Token from previous ListBooks response
  string filter = 4;      // AIP-160 filter expression (optional)
  string order_by = 5;    // AIP-132 order expression: "title desc"
}

message ListBooksResponse {
  repeated Book books = 1;
  string next_page_token = 2; // Empty when no more pages
  int32 total_size = 3;       // AIP-132: total matching resources (expensive; omit if unknown)
}

message CreateBookRequest {
  string parent = 1;  // Required: publishers/{publisher}
  Book book = 2;      // Required: the resource to create (name field ignored if set)
  string book_id = 3; // Optional: client-specified resource ID
}

message UpdateBookRequest {
  Book book = 1;                        // Required: the resource with updated fields
  google.protobuf.FieldMask update_mask = 2; // Required: which fields to update
}

message DeleteBookRequest {
  string name = 1; // Required: the resource name
}
```

**AIP resource naming rules:**
- Names are hierarchical: `publishers/pub-1/books/book-99`
- Always use the singular noun, snake_case
- The `name` field is immutable after creation
- Collections are pluralized: `publishers`, `books`

---

## 5. Versioning Strategy

There are two canonical approaches:

**Package versioning (recommended for major breaking changes):**
```proto
// v1 package
syntax = "proto3";
package mycompany.books.v1;
option go_package = "example.com/mycompany/books/v1;booksv1";

// v2 package — entirely separate proto files, separate generated code
syntax = "proto3";
package mycompany.books.v2;
option go_package = "example.com/mycompany/books/v2;booksv2";
```

Clients import `booksv1` or `booksv2` explicitly. The server implements both simultaneously during the migration window, routes based on `:path` prefix (`/mycompany.books.v1.BookService/` vs v2).

**Minor evolution within a version (preferred for additive changes):**
Stay on v1, add new fields, new methods, new RPCs. Reserve deprecated fields. Keep the endpoint the same. No code changes required for existing clients.

The rule of thumb: **breaking changes require a new package version**. Additive changes don't.

---

## 6. The gRPC Error Model

gRPC has two layers of error information:

1. **Status code** (`grpc-status` trailer): a 16-code enum. This is the coarse signal.
2. **Status message** (`grpc-message` trailer): a human-readable string. Never parse this programmatically.
3. **Error details**: structured error information attached to a `google.rpc.Status` proto.

```go
import (
    "google.golang.org/grpc/codes"
    "google.golang.org/grpc/status"
    epb "google.golang.org/genproto/googleapis/rpc/errdetails"
)

// Return a rich error with details
func (s *BookService) GetBook(ctx context.Context, req *pb.GetBookRequest) (*pb.Book, error) {
    if req.Name == "" {
        st, _ := status.New(codes.InvalidArgument, "name is required").
            WithDetails(&epb.BadRequest{
                FieldViolations: []*epb.BadRequest_FieldViolation{{
                    Field:       "name",
                    Description: "must be non-empty; format: publishers/{p}/books/{b}",
                }},
            })
        return nil, st.Err()
    }

    book, err := s.db.GetBook(ctx, req.Name)
    if errors.Is(err, db.ErrNotFound) {
        st, _ := status.New(codes.NotFound, "book not found").
            WithDetails(&epb.ResourceInfo{
                ResourceType: "Book",
                ResourceName: req.Name,
                Description:  "The requested book does not exist or was deleted.",
            })
        return nil, st.Err()
    }
    if err != nil {
        return nil, status.Errorf(codes.Internal, "database error: %v", err)
    }
    return book, nil
}

// Client: extract error details
func handleError(err error) {
    st := status.Convert(err)
    fmt.Printf("Code: %v, Message: %s\n", st.Code(), st.Message())
    for _, detail := range st.Details() {
        switch v := detail.(type) {
        case *epb.BadRequest:
            for _, f := range v.FieldViolations {
                fmt.Printf("  field %q: %s\n", f.Field, f.Description)
            }
        case *epb.ResourceInfo:
            fmt.Printf("  resource %s %q not found\n", v.ResourceType, v.ResourceName)
        case *epb.RetryInfo:
            fmt.Printf("  retry after: %v\n", v.RetryDelay.AsDuration())
        }
    }
}
```

**Standard error detail types** (`google.rpc.errdetails`):
- `BadRequest` — field validation failures
- `ResourceInfo` — which resource was not found
- `RetryInfo` — when to retry (accompanies `RESOURCE_EXHAUSTED`, `UNAVAILABLE`)
- `DebugInfo` — stack traces (server-side only, never send to external clients)
- `QuotaFailure` — quota exceeded details
- `PreconditionFailure` — which precondition was violated

---

## 7. Pagination

For list operations returning large result sets, AIP-132 cursor-based pagination is preferred over offset pagination:

```proto
message ListEventsRequest {
  string parent = 1;
  int32 page_size = 2;   // 0 → default (server decides); clamp to max server allows
  string page_token = 3; // opaque cursor from previous response
}

message ListEventsResponse {
  repeated Event events = 1;
  string next_page_token = 2; // empty → last page
}
```

Server-side implementation:

```go
func (s *EventService) ListEvents(ctx context.Context, req *pb.ListEventsRequest) (*pb.ListEventsResponse, error) {
    pageSize := req.PageSize
    if pageSize <= 0 {
        pageSize = 20
    }
    if pageSize > 100 {
        pageSize = 100
    }

    // Decode cursor (opaque base64 of an internal position)
    var cursor EventCursor
    if req.PageToken != "" {
        if err := decodeCursor(req.PageToken, &cursor); err != nil {
            return nil, status.Errorf(codes.InvalidArgument, "invalid page_token: %v", err)
        }
    }

    events, nextCursor, err := s.db.ListEvents(ctx, req.Parent, cursor, int(pageSize)+1)
    if err != nil {
        return nil, status.Errorf(codes.Internal, "list events: %v", err)
    }

    resp := &pb.ListEventsResponse{}
    if len(events) > int(pageSize) {
        events = events[:pageSize]
        resp.NextPageToken = encodeCursor(nextCursor)
    }
    resp.Events = events
    return resp, nil
}
```

Cursor pagination advantages over offset pagination:
- Stable under concurrent inserts/deletes (no skip-N rows that drift)
- O(1) server cost per page (no COUNT(*) needed)
- Safe to cache: the cursor encodes a position, not a count

---

## 8. `buf` and Breaking Change Detection

`buf` is the modern protobuf toolchain. It enforces AIP rules and detects breaking changes in CI:

```bash
# buf.yaml — module configuration
# version: v1
# lint:
#   use:
#     - DEFAULT
#     - COMMENTS
#   except:
#     - PACKAGE_VERSION_SUFFIX  # allow if you have another versioning strategy
# breaking:
#   use:
#     - FILE

# Check for breaking changes against main branch
buf breaking --against '.git#branch=main'

# Or against a pushed Git tag
buf breaking --against '.git#tag=v1.0.0'

# Generate code
buf generate
```

`buf breaking` checks:
- Field numbers removed without `reserved`
- Field types changed (wire-incompatible)
- Fields moved in/out of `oneof`
- RPCs removed
- RPC request/response types changed
- Enums values removed without `reserved`

Add to CI before merging any proto changes:
```yaml
# .github/workflows/proto.yml
- name: buf breaking
  run: buf breaking --against '.git#branch=main'
```

---

## ASCII Diagram: Safe vs Breaking Changes Summary

```
proto3 field lifecycle:
                                        ┌─────────────────────┐
  Add new field        ──────────────── │  SAFE               │
  with new field num   (unknown to old) │  old clients ignore  │
                                        └─────────────────────┘

  Rename a field       ──────────────── │  SAFE (wire)        │
  (same field number)                   │  names not on wire   │
                                        └─────────────────────┘

  Remove a field,      ──────────────── │  SAFE               │
  add reserved N                        │  number never reused │
                                        └─────────────────────┘

  Remove without       ──────────────── │  DANGEROUS          │
  reserved                              │  future reuse = data │
                                        │  corruption          │
                                        └─────────────────────┘

  Renumber a field     ──────────────── │  BREAKING           │
                                        │  old data reads from │
                                        │  wrong field         │
                                        └─────────────────────┘

  Change int32 → int64 ──────────────── │  BREAKING           │
  (same field number)                   │  truncates high bits │
                                        └─────────────────────┘
```

---

## Debugging

**Check a .proto for lint and breaking changes:**
```bash
buf lint
buf breaking --against '.git#branch=main'
```

**Decode an error details proto from a gRPC status:**
```bash
# If grpcurl returns an error with details, they appear in the JSON response
grpcurl -plaintext -d '{}' localhost:9090 mypackage.MyService/MyMethod 2>&1 | \
  python3 -c "import sys,json; d=json.load(sys.stdin); print(d.get('details',''))"
```

**Inspect field presence in proto3 (optional fields):**
```go
// Use proto.HasExtension or check the has_ accessor if using proto2 semantics
// In proto3, check if the value differs from the zero value
if req.PageSize != 0 {
    // caller explicitly set a page size
}
```

**Validate field numbers with protoc:**
```bash
protoc --decode_raw < message.bin   # raw decode without .proto file
```

---

## Checkpoint

**Q1: You rename field `user_id` to `account_id` (same field number 1). Is this breaking?**
A: At the wire level, no — field names are not encoded. But it's breaking for JSON/text format and for any reflection-based tooling. It's also confusing for humans. Use `reserved "user_id"` and add the rename with a comment in the new field, but do not reuse the name.

**Q2: What is `reserved` preventing?**
A: It prevents a field number (or name) from being reused in a future version of the same message. Without it, a future developer adding a field could unknowingly pick a retired number, causing old clients to interpret new data as the old, incompatible field.

**Q3: When should you create a v2 package instead of evolving v1 in place?**
A: When you need to make a breaking change: renumber fields, remove required fields (proto2), fundamentally change method semantics, or change the resource model. Additive changes (new fields, new methods) can stay in v1.

**Q4: What's wrong with offset pagination (`LIMIT 20 OFFSET 100`) for a live feed?**
A: Under concurrent writes, items shift position. A row inserted before offset 100 during pagination causes the next page to skip an item (offset moved right). Cursor pagination encodes a stable position (e.g., the last item's ID or timestamp) independent of inserts elsewhere.

**Q5: Which error code should a server return when the caller sends a negative `page_size`?**
A: `INVALID_ARGUMENT` — the caller sent malformed input. `FAILED_PRECONDITION` is for requests that are valid input but fail because of server state. `INTERNAL` is for unexpected server errors. `INVALID_ARGUMENT` maps to HTTP 400.
