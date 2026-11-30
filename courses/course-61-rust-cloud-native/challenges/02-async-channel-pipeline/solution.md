# Solution: Async Channel Pipeline

## Key Insight

The pipeline relies on channel closure as an end-of-stream signal. When a `Sender` is dropped, the corresponding `Receiver::recv()` returns `None`. Each stage drops its sender when done processing, propagating the termination signal downstream.

## Complete `src/lib.rs`

```rust
use tokio::sync::mpsc;

pub async fn stage_generator(tx: mpsc::Sender<u64>, count: u64) {
    for i in 0..count {
        if tx.send(i).await.is_err() {
            break;  // downstream dropped; stop early
        }
    }
    // tx is dropped here — signals end of stream to stage_transform
}

pub async fn stage_transform(mut rx: mpsc::Receiver<u64>, tx: mpsc::Sender<u64>) {
    while let Some(item) = rx.recv().await {
        if tx.send(item * 3).await.is_err() {
            break;
        }
    }
    // tx dropped here — signals end of stream to stage_accumulate
}

pub async fn stage_accumulate(mut rx: mpsc::Receiver<u64>) -> u64 {
    let mut sum = 0u64;
    while let Some(item) = rx.recv().await {
        sum += item;
    }
    sum
}

pub async fn run_pipeline(count: u64) -> u64 {
    let (gen_tx, gen_rx) = mpsc::channel::<u64>(64);
    let (xfm_tx, xfm_rx) = mpsc::channel::<u64>(64);

    tokio::spawn(stage_generator(gen_tx, count));
    tokio::spawn(stage_transform(gen_rx, xfm_tx));
    let handle = tokio::spawn(stage_accumulate(xfm_rx));

    handle.await.unwrap()
}
```

## Why Channel Capacity Matters

A channel capacity of 64 means stages can buffer up to 64 items between them. Too small (capacity 1) causes head-to-tail synchronization and reduces throughput. Too large wastes memory. 64 is a good default for sequential pipelines.

## Why `JoinHandle` on Stage 3 Only

Stages 1 and 2 signal completion by dropping their senders. We only need to `await` Stage 3's handle to get the accumulated value. Stages 1 and 2 will naturally complete before Stage 3 (since Stage 3 blocks until its receiver is empty, which happens after Stages 1 and 2 have dropped their senders).
