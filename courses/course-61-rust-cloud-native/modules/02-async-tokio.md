# Module 02 — Async Rust & Tokio

## Why Async?

Thread-per-connection models cap out around 10K concurrent connections on typical hardware due to OS scheduler overhead and 8 MB stack allocations per thread. Async Rust enables millions of concurrent tasks by multiplexing them onto a small thread pool, with zero overhead at suspension points — the compiler transforms `async fn` bodies into state machines that occupy only the memory they actually need.

---

## 1. The `Future` Trait

Everything in async Rust is built on one trait:

```rust
pub trait Future {
    type Output;
    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<Self::Output>;
}

pub enum Poll<T> {
    Ready(T),
    Pending,
}
```

A `Future` is a value that might not have completed yet. `poll` advances the state machine one step. If it cannot make progress (e.g., waiting for I/O), it registers a waker via `cx.waker()` and returns `Poll::Pending`. The runtime calls `poll` again when the waker fires.

The critical invariant: **a future only gets polled again if its waker has been called.** This is what makes async Rust efficient — no busy-spinning.

---

## 2. `async/await` Desugaring

The compiler transforms `async fn` and `.await` into an enum that implements `Future`. Each suspension point (`.await`) becomes an enum variant that stores the state needed to resume:

```rust
async fn read_two(r: &mut impl AsyncRead) -> (u8, u8) {
    let a = read_byte(r).await;
    let b = read_byte(r).await;
    (a, b)
}
```

Desugars roughly to:

```rust
enum ReadTwoFuture<'r, R> {
    State0 { r: &'r mut R },
    State1 { r: &'r mut R, a: u8, sub: ReadByteFuture<'r, R> },
    State2 { r: &'r mut R, a: u8, b: u8 },
    Done,
}

impl<'r, R: AsyncRead> Future for ReadTwoFuture<'r, R> {
    type Output = (u8, u8);
    fn poll(self: Pin<&mut Self>, cx: &mut Context<'_>) -> Poll<(u8, u8)> {
        // Drives the state machine forward
        todo!()
    }
}
```

Each state stores only the variables alive at that suspension point — this is why async futures can be much smaller than OS threads.

### Why `Pin`?

The state machine stores references between its own fields (e.g., `sub` holds a borrow of `r` which is also stored in the same struct). Moving the future after those internal references are set would invalidate them. `Pin<&mut Self>` prevents the future from being moved after it has been polled at least once.

---

## 3. The Tokio Runtime

Tokio is a multi-threaded async runtime for Rust. Its architecture:

- **Executor:** A thread pool (default: one thread per CPU). Each thread runs a work-stealing scheduler loop.
- **Reactor:** An OS-level I/O event loop (epoll on Linux, kqueue on macOS, IOCP on Windows) that maps file descriptor readiness to waker calls.
- **Timer wheel:** Hierarchical timing wheels for `tokio::time::sleep` with sub-millisecond precision.

```rust
#[tokio::main]
async fn main() {
    // This macro expands to:
    // let rt = tokio::runtime::Runtime::new().unwrap();
    // rt.block_on(async { ... });
}
```

For fine-grained control, build the runtime manually:

```rust
let rt = tokio::runtime::Builder::new_multi_thread()
    .worker_threads(4)
    .enable_all()
    .build()
    .unwrap();

rt.block_on(async { /* ... */ });
```

---

## 4. Task Spawning

`tokio::spawn` creates a lightweight task. Tasks are scheduled across the thread pool. The returned `JoinHandle<T>` lets you await the result:

```rust
let handle = tokio::spawn(async {
    tokio::time::sleep(Duration::from_millis(100)).await;
    42u64
});

let result = handle.await.unwrap();  // Result<u64, JoinError>
```

Tasks must be `'static` and `Send` (for multi-threaded runtime). If you need to pass non-`Send` data, use `tokio::task::spawn_local` with a `LocalSet`.

**`JoinSet`** is the idiomatic way to manage a dynamic collection of tasks:

```rust
let mut set = JoinSet::new();
for i in 0..10 {
    set.spawn(async move { i * i });
}

while let Some(res) = set.join_next().await {
    println!("{}", res.unwrap());
}
```

---

## 5. Channels

Tokio provides four channel primitives:

### `mpsc` — Multi-Producer, Single-Consumer

The workhorse for passing work to a single consumer task:

```rust
let (tx, mut rx) = tokio::sync::mpsc::channel::<String>(32);

// Clone tx for each producer
let tx2 = tx.clone();
tokio::spawn(async move { tx2.send("hello".into()).await.unwrap(); });
tokio::spawn(async move { tx.send("world".into()).await.unwrap(); });

while let Some(msg) = rx.recv().await {
    println!("{msg}");
}
```

The channel capacity (32 above) bounds memory usage. When the buffer is full, `send` applies backpressure — the sender `.await`s until space is available.

### `oneshot` — Single-Value Response

Used for request/response patterns. The sender can only send once:

```rust
let (tx, rx) = tokio::sync::oneshot::channel::<u64>();
tokio::spawn(async move { tx.send(42).unwrap(); });
let val = rx.await.unwrap();
```

### `broadcast` — Multi-Producer, Multi-Consumer Fan-out

Every active receiver sees every message. Late receivers miss messages sent before they subscribed:

```rust
let (tx, mut rx1) = tokio::sync::broadcast::channel::<String>(16);
let mut rx2 = tx.subscribe();
tx.send("event".into()).unwrap();
println!("{}", rx1.recv().await.unwrap());
println!("{}", rx2.recv().await.unwrap());
```

### `watch` — Latest-Value Channel

Holds one value. Any number of receivers can read the latest value. Used for config propagation and health signals:

```rust
let (tx, mut rx) = tokio::sync::watch::channel("initial");
tx.send("updated").unwrap();
rx.changed().await.unwrap();
println!("{}", *rx.borrow());
```

---

## 6. The `select!` Macro

`select!` polls multiple futures concurrently and executes the branch of the first one that completes:

```rust
tokio::select! {
    result = tcp_stream.read(&mut buf) => {
        println!("got {} bytes", result?);
    }
    _ = tokio::time::sleep(Duration::from_secs(5)) => {
        println!("timeout");
    }
    _ = shutdown_signal.recv() => {
        println!("shutting down");
        return;
    }
}
```

Uncompleted futures are dropped when a branch fires, cancelling their work. This is intentional: `select!` enables timeout and cancellation patterns that are impossible with threads.

**Cancellation safety:** A future is cancellation-safe if it can be dropped at any `.await` point without losing data. `mpsc::Receiver::recv()` is cancellation-safe; `AsyncRead::read_exact()` is not (partial reads would be lost). Always check the docs.

---

## 7. Blocking Code in Async Context

Blocking a Tokio worker thread starves other tasks on that thread. For CPU-intensive work, use `spawn_blocking`:

```rust
let result = tokio::task::spawn_blocking(|| {
    // runs on a dedicated blocking thread pool, not the async worker pool
    expensive_cpu_work()
}).await.unwrap();
```

Tokio maintains a separate unbounded-ish thread pool for blocking tasks. The async worker pool (default: num_cpus threads) is never blocked.

---

## 8. Async Traits

The `async_trait` crate enables async methods in traits (required before Rust 1.75, optional since):

```rust
#[async_trait::async_trait]
trait Fetcher {
    async fn fetch(&self, url: &str) -> Result<String, reqwest::Error>;
}
```

Since Rust 1.75, return-position `impl Trait` and `async fn` in traits are stable, though object safety restrictions apply. For `dyn Trait`, `async_trait` is still common.

---

## 9. Common Pitfalls

| Pitfall | Cause | Fix |
|---|---|---|
| `future is not Send` | Holding a `Rc`, `Cell`, or non-`Send` guard across `.await` | Use `Arc`/`Mutex`, or drop the guard before `.await` |
| Deadlock | `Mutex::lock().await` while holding another lock | Use `tokio::sync::Mutex`; acquire in consistent order |
| Dropped receiver | `mpsc::Sender::send` returns `Err` when receiver is dropped | Handle `SendError`; don't `unwrap()` sends in production |
| Missed wakeup | Rolling your own `Future` without calling `cx.waker().wake()` | Always register the waker before returning `Pending` |
| `block_on` inside async | Panics at runtime; nests runtimes | Use `spawn_blocking` for CPU work, never nested `block_on` |

---

## Summary

| Primitive | Use Case |
|---|---|
| `Future` + `poll` | The base trait; understand to debug advanced issues |
| `tokio::spawn` | Fire-and-forget or awaitable background task |
| `mpsc::channel` | Distribute work to a single consumer with backpressure |
| `oneshot::channel` | Request/response between two tasks |
| `broadcast::channel` | Event fan-out to multiple consumers |
| `watch::channel` | Propagate latest config/state to any number of readers |
| `select!` | Race futures; implement timeout and graceful shutdown |
| `spawn_blocking` | Offload CPU-bound or blocking-I/O work off the async pool |

**Next:** Module 03 covers structured error handling — `thiserror`, `anyhow`, and designing error hierarchies for APIs.

## Debugging Async Tokio

Async bugs are silent — the program compiles but tasks hang, stall, or consume 100% CPU with no output.

| Symptom | Likely cause | Fix |
|---|---|---|
| "future cannot be sent between threads safely" compile error | Future holds a non-`Send` type (`Rc`, `RefCell`, mutex guard) across `.await` | Replace `Rc` with `Arc`; drop mutex guards before `.await` points |
| All Tokio tasks hang; no progress | Blocking call on a worker thread starving the event loop | Move blocking I/O or CPU work to `spawn_blocking`; never call `std::thread::sleep` in async code |
| `mpsc::Sender::send` returns `Err` unexpectedly | Receiver was dropped; channel closed from the consumer side | Handle `SendError` explicitly; restructure to ensure the receiver outlives all senders |
| `select!` branch fires but expected result is missing | Cancelled future was not cancellation-safe; partial read lost | Use cancellation-safe primitives; buffer received data before `.await` |
| Tokio panics: "Cannot start a runtime from within a runtime" | `block_on` called inside an async context | Use `spawn_blocking` for synchronous work; restructure to avoid nested runtime creation |
| Custom `Future` impl returns `Pending` but is never polled again | Waker not registered before returning `Pending` | Call `cx.waker().wake_by_ref()` after registering an I/O interest; always register before returning `Pending` |
| `broadcast` receiver misses early messages | Receiver subscribed after messages were already sent | Use `watch` channel for latest-value semantics; subscribe before the sender starts emitting |

### Diagnose each

```bash
# Enable Tokio Console for task-level debugging
# In Cargo.toml: tokio-console = "0.1"
# In main: console_subscriber::init();
TOKIO_CONSOLE_BIND=127.0.0.1:6669 cargo run

# In another terminal:
tokio-console

# Detect blocking-in-async via Tokio instrumentation
RUST_LOG=tokio=trace cargo run 2>&1 | grep -E "blocking|block_on|poll took"

# Verify Send bounds at compile time
cargo check 2>&1 | grep -E "Send|Sync|not satisfied"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Describe the `Future` trait: what `poll` returns, what a waker does, and why a future is only polled again after its waker fires.
2. Sketch the state machine that `async fn read_two(r) -> (u8, u8)` desugars into and explain why `Pin<&mut Self>` is required by `poll`.
3. Describe the Tokio runtime architecture: the executor thread pool, the reactor (epoll/kqueue), and the timer wheel.
4. Explain the difference between `tokio::spawn` and `tokio::task::spawn_local` and state when you use each.
5. Compare `mpsc`, `oneshot`, `broadcast`, and `watch` channels: their producer/consumer topology and the right use case for each.
6. Explain what cancellation safety means in the context of `select!` and state whether `mpsc::Receiver::recv` is cancellation-safe.
7. Explain why calling `std::thread::sleep` inside a Tokio async task is dangerous and state the correct alternative.
8. Describe two-phase borrowing in NLL and give an example where it allows code that strict borrow rules would reject.

➡ Next: Module 3 — Error Handling Patterns
