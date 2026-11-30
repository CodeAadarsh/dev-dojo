# Challenge: Async Channel Pipeline

## Objective

Implement a 3-stage async processing pipeline using `tokio::sync::mpsc` channels. The pipeline must:

1. **Stage 1 — Generator**: produce items `0..1000u64` and send them to Stage 2
2. **Stage 2 — Transform**: receive each item, multiply it by 3, and send to Stage 3
3. **Stage 3 — Accumulator**: receive each transformed item and sum them

The pipeline stages run as concurrent Tokio tasks. The final sum must equal the mathematical result of `(0..1000).map(|n| n * 3).sum()` = `1_498_500`.

## Constraints

- Each stage must be a separate `tokio::spawn`-ed task
- Stages communicate exclusively via `mpsc::channel`; no shared state
- All 1000 items must be processed in the order they were generated
- The pipeline must complete in under 5 seconds

## Setup

```bash
bash ~/.kube-dojo-work/rust-cloud-native/02-async-channel-pipeline/setup.sh
```

Working directory: `~/.kube-dojo-work/rust-cloud-native/02-async-channel-pipeline/`

## Verification

```bash
bash verify.sh
```
