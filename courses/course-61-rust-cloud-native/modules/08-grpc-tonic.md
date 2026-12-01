# Module 08 — gRPC with Tonic

## Why tonic?

tonic is the dominant Rust gRPC library. It is built on hyper (HTTP/2) and tokio (async runtime), generates Rust code from `.proto` files via `prost`, and supports all four gRPC streaming modes: unary, server-streaming, client-streaming, and bidirectional streaming.

It is used in production by projects ranging from embedded Kubernetes control planes to high-throughput financial services.

---

## 1. Project Setup

```toml
# Cargo.toml
[dependencies]
tonic = "0.11"
prost = "0.12"
tokio = { version = "1", features = ["full"] }
tokio-stream = "0.1"

[build-dependencies]
tonic-build = "0.11"
```

`build.rs` compiles your proto file:

```rust
// build.rs
fn main() -> Result<(), Box<dyn std::error::Error>> {
    tonic_build::configure()
        .build_server(true)
        .build_client(true)
        .compile(&["proto/chat.proto"], &["proto"])?;
    Ok(())
}
```

---

## 2. Proto Definition

```protobuf
// proto/chat.proto
syntax = "proto3";
package chat;

service ChatService {
    // Unary
    rpc SendMessage (MessageRequest) returns (MessageResponse);

    // Server streaming
    rpc GetHistory (HistoryRequest) returns (stream MessageResponse);

    // Client streaming
    rpc UploadMessages (stream MessageRequest) returns (UploadResult);

    // Bidirectional streaming
    rpc Chat (stream MessageRequest) returns (stream MessageResponse);
}

message MessageRequest {
    string sender = 1;
    string text   = 2;
}

message MessageResponse {
    string sender    = 1;
    string text      = 2;
    int64  timestamp = 3;
}

message HistoryRequest { string channel = 1; }
message UploadResult   { int32 count    = 1; }
```

---

## 3. Implementing the Server

```rust
use tonic::{transport::Server, Request, Response, Status, Streaming};
use tokio_stream::wrappers::ReceiverStream;
use tokio::sync::mpsc;

pub mod chat {
    tonic::include_proto!("chat");
}
use chat::chat_service_server::{ChatService, ChatServiceServer};
use chat::*;

#[derive(Default)]
struct MyChatService;

#[tonic::async_trait]
impl ChatService for MyChatService {
    // 1. Unary
    async fn send_message(
        &self,
        req: Request<MessageRequest>,
    ) -> Result<Response<MessageResponse>, Status> {
        let msg = req.into_inner();
        Ok(Response::new(MessageResponse {
            sender: msg.sender,
            text: msg.text.to_uppercase(),
            timestamp: chrono::Utc::now().timestamp(),
        }))
    }

    // 2. Server streaming
    type GetHistoryStream = ReceiverStream<Result<MessageResponse, Status>>;

    async fn get_history(
        &self,
        req: Request<HistoryRequest>,
    ) -> Result<Response<Self::GetHistoryStream>, Status> {
        let (tx, rx) = mpsc::channel(16);
        let channel = req.into_inner().channel;
        tokio::spawn(async move {
            for i in 0..5u64 {
                let msg = MessageResponse {
                    sender: "history".into(),
                    text: format!("message {i} from {channel}"),
                    timestamp: i as i64,
                };
                if tx.send(Ok(msg)).await.is_err() { break; }
            }
        });
        Ok(Response::new(ReceiverStream::new(rx)))
    }

    // 3. Client streaming
    async fn upload_messages(
        &self,
        req: Request<Streaming<MessageRequest>>,
    ) -> Result<Response<UploadResult>, Status> {
        let mut stream = req.into_inner();
        let mut count = 0i32;
        while let Some(msg) = stream.message().await? {
            println!("received: {} - {}", msg.sender, msg.text);
            count += 1;
        }
        Ok(Response::new(UploadResult { count }))
    }

    // 4. Bidirectional streaming
    type ChatStream = ReceiverStream<Result<MessageResponse, Status>>;

    async fn chat(
        &self,
        req: Request<Streaming<MessageRequest>>,
    ) -> Result<Response<Self::ChatStream>, Status> {
        let mut inbound = req.into_inner();
        let (tx, rx) = mpsc::channel(16);
        tokio::spawn(async move {
            while let Some(Ok(msg)) = inbound.message().await {
                let reply = MessageResponse {
                    sender: "server".into(),
                    text: format!("echo: {}", msg.text),
                    timestamp: chrono::Utc::now().timestamp(),
                };
                if tx.send(Ok(reply)).await.is_err() { break; }
            }
        });
        Ok(Response::new(ReceiverStream::new(rx)))
    }
}

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let addr = "0.0.0.0:50051".parse()?;
    Server::builder()
        .add_service(ChatServiceServer::new(MyChatService))
        .serve(addr)
        .await?;
    Ok(())
}
```

---

## 4. gRPC Client

```rust
use chat::chat_service_client::ChatServiceClient;
use tokio_stream::iter;

#[tokio::main]
async fn main() -> Result<(), Box<dyn std::error::Error>> {
    let mut client = ChatServiceClient::connect("http://localhost:50051").await?;

    // Unary
    let res = client.send_message(MessageRequest {
        sender: "alice".into(),
        text:   "hello".into(),
    }).await?;
    println!("unary: {:?}", res.into_inner());

    // Server streaming
    let mut stream = client.get_history(HistoryRequest {
        channel: "general".into(),
    }).await?.into_inner();
    while let Some(msg) = stream.message().await? {
        println!("history: {}", msg.text);
    }

    // Bidirectional streaming
    let outbound = iter(vec![
        MessageRequest { sender: "alice".into(), text: "ping".into() },
        MessageRequest { sender: "alice".into(), text: "pong".into() },
    ]);
    let mut bidi = client.chat(outbound).await?.into_inner();
    while let Some(msg) = bidi.message().await? {
        println!("bidi reply: {}", msg.text);
    }

    Ok(())
}
```

---

## 5. Interceptors

Interceptors attach cross-cutting logic (authentication, tracing, rate limiting) to requests and responses:

```rust
use tonic::{Request, Status};

fn auth_interceptor(mut req: Request<()>) -> Result<Request<()>, Status> {
    let token = req
        .metadata()
        .get("authorization")
        .and_then(|v| v.to_str().ok())
        .ok_or_else(|| Status::unauthenticated("missing authorization header"))?;

    if !token.starts_with("Bearer valid_") {
        return Err(Status::unauthenticated("invalid token"));
    }

    // Attach parsed identity to extensions for use in handlers
    req.extensions_mut().insert(UserId("alice".into()));
    Ok(req)
}

// Server-side: wrap the service
Server::builder()
    .add_service(ChatServiceServer::with_interceptor(MyChatService, auth_interceptor))
    .serve(addr)
    .await?;

// Client-side: wrap the client
let channel = tonic::transport::Channel::from_static("http://localhost:50051").connect().await?;
let client = ChatServiceClient::with_interceptor(channel, |mut req: Request<()>| {
    req.metadata_mut().insert("authorization", "Bearer valid_token123".parse().unwrap());
    Ok(req)
});
```

---

## 6. gRPC Reflection

Reflection allows gRPC clients (like `grpcurl`) to discover available services without a proto file:

```toml
[dependencies]
tonic-reflection = "0.11"
```

```rust
use tonic_reflection::server::Builder as ReflectionBuilder;

let reflection = ReflectionBuilder::configure()
    .register_encoded_file_descriptor_set(chat::FILE_DESCRIPTOR_SET)
    .build()
    .unwrap();

Server::builder()
    .add_service(ChatServiceServer::new(MyChatService))
    .add_service(reflection)
    .serve(addr)
    .await?;
```

```bash
# Now you can introspect without the proto file
grpcurl -plaintext localhost:50051 list
grpcurl -plaintext -d '{"sender":"alice","text":"hi"}' localhost:50051 chat.ChatService/SendMessage
```

---

## 7. TLS Configuration

```rust
let tls = tonic::transport::ServerTlsConfig::new()
    .identity(tonic::transport::Identity::from_pem(
        tokio::fs::read("server.crt").await?,
        tokio::fs::read("server.key").await?,
    ));

Server::builder()
    .tls_config(tls)?
    .add_service(ChatServiceServer::new(MyChatService))
    .serve(addr)
    .await?;
```

---

## 8. Error Handling in gRPC

gRPC has 16 status codes. Map your domain errors to them:

```rust
impl From<AppError> for Status {
    fn from(e: AppError) -> Status {
        match e {
            AppError::NotFound(msg)     => Status::not_found(msg),
            AppError::Unauthorized      => Status::unauthenticated("unauthorized"),
            AppError::Validation(msg)   => Status::invalid_argument(msg),
            AppError::RateLimit(secs)   => Status::resource_exhausted(format!("retry after {secs}s")),
            AppError::Internal(e)       => {
                tracing::error!("internal error: {e:#}");
                Status::internal("internal server error")  // never leak details
            }
        }
    }
}
```

---

## Summary

| Feature | API |
|---|---|
| Unary RPC | `async fn method(&self, Request<Req>) -> Result<Response<Res>, Status>` |
| Server streaming | Returns `Response<impl Stream<Item=Result<Res,Status>>>` |
| Client streaming | Receives `Request<Streaming<Req>>` |
| Bidirectional | Receives `Streaming<Req>`, returns `Stream<Res>` |
| Interceptors | `fn(Request<()>) -> Result<Request<()>, Status>` |
| Reflection | `tonic-reflection` crate; enables `grpcurl` introspection |
| TLS | `ServerTlsConfig` / `ClientTlsConfig` on builder |

**Next:** Module 09 covers memory-safety auditing — Miri for undefined behavior detection, cargo-geiger, and comparing Rust's guarantees against equivalent C/C++ code.
