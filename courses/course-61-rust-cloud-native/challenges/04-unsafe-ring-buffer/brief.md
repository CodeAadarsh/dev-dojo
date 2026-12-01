# Challenge: Unsafe Ring Buffer

## Objective

Complete the implementation of a fixed-capacity ring buffer using `unsafe` Rust and raw pointers. The implementation must:

1. Use `std::alloc::alloc`/`dealloc` directly (no `Vec`)
2. Use raw pointer arithmetic for reads and writes
3. Pass all tests with `cargo test`
4. Pass all Miri tests with `cargo +nightly miri test` (no undefined behavior)

## What is Provided

The scaffold defines the struct layout and the public API. The `push`, `pop`, and `drop` implementations are stubs. The key challenge is writing `push` and `pop` with correct raw pointer arithmetic and implementing `Drop` to free the allocation without double-freeing or leaking.

## Miri Requirement

Miri detects stacked-borrows violations, uninitialized reads, and use-after-free. Your implementation must pass `cargo +nightly miri test` — this proves the code has no undefined behavior.

If you do not have nightly Rust:
```bash
rustup install nightly
rustup +nightly component add miri
```

## Setup

```bash
bash ~/.kube-dojo-work/rust-cloud-native/04-unsafe-ring-buffer/setup.sh
```

## Verification

```bash
bash verify.sh
```
