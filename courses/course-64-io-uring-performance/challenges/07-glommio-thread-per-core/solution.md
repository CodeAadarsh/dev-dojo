# Solution — Glommio Thread-per-Core HTTP Server

## Completed src/lib.rs

```rust
use glommio::net::TcpListener;
use futures_lite::io::{AsyncReadExt, AsyncWriteExt};

pub const PORT: u16 = 9083;
pub const MAX_CONNECTIONS: usize = 10;

static HTTP_200: &[u8] = b"HTTP/1.1 200 OK\r\nContent-Length: 2\r\nConnection: close\r\n\r\nOK";

pub async fn run_server(max_connections: usize) {
    // TODO 1
    let listener = TcpListener::bind(format!("0.0.0.0:{PORT}"))
        .expect("bind failed");

    let mut served = 0usize;

    // TODO 2
    while served < max_connections {
        let (mut stream, _addr) = listener.accept().await.expect("accept failed");

        glommio::spawn_local(async move {
            let mut buf = vec![0u8; 4096];
            match stream.read(&mut buf).await {
                Ok(n) if n > 0 => {
                    let _ = stream.write_all(HTTP_200).await;
                }
                _ => {}
            }
        })
        .detach();

        served += 1;
    }

    println!("GLOMMIO_OK: served={served}");
}
```

## Completed src/main.rs

```rust
use glommio::{LocalExecutorBuilder, Placement};
use glommio_server::{run_server, MAX_CONNECTIONS};

fn main() {
    // TODO 3
    LocalExecutorBuilder::new(Placement::Fixed(0))
        .spawn(|| async move {
            run_server(MAX_CONNECTIONS).await;
        })
        .expect("executor spawn failed")
        .join()
        .expect("executor failed");
}
```

## Run the test

```bash
docker exec -it dojo-uring-glommio bash
cd /workspace
cargo test -- --nocapture
```

Expected output:
```
GLOMMIO_OK: served=10
GLOMMIO_TEST_OK: 10/10 requests succeeded
test tests::test_server_handles_10_requests ... ok

test result: ok. 1 passed; 0 failed; 0 ignored; 0 measured; 0 filtered out
```

## Thread-per-core explained

```text
CPU 0                          CPU 1
─────────────────────          ─────────────────────
LocalExecutorBuilder           LocalExecutorBuilder
  Placement::Fixed(0)            Placement::Fixed(1)
       │                              │
  io_uring instance 0           io_uring instance 1
  TcpListener on :9083          TcpListener on :9083
  (SO_REUSEPORT)                (SO_REUSEPORT)
       │                              │
  handles connections           handles connections
  from kernel shard 0           from kernel shard 1
       │                              │
  no locks, no sharing          no locks, no sharing
```

The kernel distributes incoming connections to whichever core's socket is least loaded. Each core processes its connections independently, with its own io_uring SQ/CQ ring. No data crosses core boundaries.

## Flag

`KUBE{glommio_thread_per_core_no_sharing}`
