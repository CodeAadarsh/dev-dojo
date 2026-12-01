# Solution: gRPC Bidirectional Stream

## Complete `count` handler in `src/lib.rs`

```rust
#[tonic::async_trait]
impl CounterService for MyCounterService {
    type CountStream = ReceiverStream<Result<CountResponse, Status>>;

    async fn count(
        &self,
        request: Request<Streaming<CountRequest>>,
    ) -> Result<Response<Self::CountStream>, Status> {
        let mut inbound = request.into_inner();
        let (tx, rx) = mpsc::channel::<Result<CountResponse, Status>>(16);

        tokio::spawn(async move {
            let mut total = 0i64;
            while let Some(Ok(req)) = inbound.message().await {
                total += req.value;
                if tx.send(Ok(CountResponse { running_total: total })).await.is_err() {
                    break;  // client disconnected
                }
            }
            // tx is dropped here — closes the response stream
        });

        Ok(Response::new(ReceiverStream::new(rx)))
    }
}
```

## Why This Pattern Works

### `ReceiverStream` as the response stream type

tonic requires the response stream type to implement `Stream<Item = Result<CountResponse, Status>>`. `tokio_stream::wrappers::ReceiverStream<T>` wraps an `mpsc::Receiver<T>` and implements `Stream`. It is the idiomatic bridge between Tokio channels and tonic streams.

### Spawning the processing task

The handler returns immediately after spawning. tonic polls the returned stream (`ReceiverStream`) and sends each item to the client as it becomes available. This decouples reading from the inbound stream from writing to the outbound stream.

### End-of-stream propagation

When the inbound stream is exhausted (`inbound.message().await` returns `None`), the loop exits and the spawned task ends, dropping `tx`. Dropping `tx` closes the `ReceiverStream`, which signals the end of the response stream to the client.

## Integration Test Notes

The test uses `tokio::time::sleep(100ms)` to let the server bind before the client connects. In production, use a readiness probe or a `TcpListener` pre-bind pattern.
