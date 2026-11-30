#!/usr/bin/env bash
# Setup for challenge 02-async-channel-pipeline
set -euo pipefail

SLUG="02-async-channel-pipeline"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
mkdir -p "$WORK/src"

cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "async-channel-pipeline"
version = "0.1.0"
edition = "2021"

[dependencies]
tokio = { version = "1", features = ["full"] }
EOF

cat > "$WORK/src/lib.rs" << 'EOF'
use tokio::sync::mpsc;

/// Stage 1: generate items 0..count and send them to `tx`.
/// Drop `tx` when done to signal end-of-stream.
pub async fn stage_generator(tx: mpsc::Sender<u64>, count: u64) {
    todo!("implement: send 0..count to tx, then drop tx")
}

/// Stage 2: receive items from `rx`, multiply each by 3, send to `tx`.
/// Returns when `rx` is exhausted (sender dropped).
pub async fn stage_transform(mut rx: mpsc::Receiver<u64>, tx: mpsc::Sender<u64>) {
    todo!("implement: receive from rx, multiply by 3, send to tx")
}

/// Stage 3: receive items from `rx`, accumulate the sum, return it.
/// Returns when `rx` is exhausted.
pub async fn stage_accumulate(mut rx: mpsc::Receiver<u64>) -> u64 {
    todo!("implement: sum all received values and return the total")
}

/// Runs the full 3-stage pipeline and returns the final accumulated sum.
pub async fn run_pipeline(count: u64) -> u64 {
    todo!("implement: wire stages with channels and tokio::spawn each stage")
}

#[cfg(test)]
mod tests {
    use super::*;

    #[tokio::test]
    async fn test_pipeline_sum_1000() {
        let result = run_pipeline(1000).await;
        // sum of (0..1000).map(|n| n * 3) = 3 * (0+1+...+999) = 3 * 999*1000/2 = 1_498_500
        assert_eq!(result, 1_498_500, "pipeline sum mismatch");
    }

    #[tokio::test]
    async fn test_pipeline_sum_small() {
        // 0*3 + 1*3 + 2*3 + 3*3 + 4*3 = 0 + 3 + 6 + 9 + 12 = 30
        let result = run_pipeline(5).await;
        assert_eq!(result, 30);
    }

    #[tokio::test]
    async fn test_pipeline_empty() {
        let result = run_pipeline(0).await;
        assert_eq!(result, 0);
    }

    #[tokio::test]
    async fn test_pipeline_single() {
        // only item 0: 0 * 3 = 0
        let result = run_pipeline(1).await;
        assert_eq!(result, 0);
    }
}
EOF

echo "Setup complete: $WORK"
echo "Implement the TODO functions in src/lib.rs"
echo "Run: cargo test to check your work"