# Challenge: WASM String Filter

## Objective

Compile a Rust program to `wasm32-wasi` that exports a `transform` function. The function reads from stdin, applies a transformation (reverse all words, uppercase the result), and writes to stdout.

The verifier checks that:
1. The `.wasm` binary exists
2. It exports a `_start` symbol (WASI entry point)
3. If `wasmtime` is installed, it runs the binary and validates the output

## Specification

Write a `main.rs` for a `wasm32-wasi` binary that:
- Reads all of stdin into a String
- For each line: splits on whitespace, reverses the order of words, uppercases the result, then prints it
- Flushes stdout before exiting

Example:
```
Input:  "hello world foo"
Output: "FOO WORLD HELLO"
```

## Setup

```bash
bash ~/.kube-dojo-work/rust-cloud-native/05-wasm-filter-wasi/setup.sh
```

This creates the Rust project. Build it with:
```bash
cd ~/.kube-dojo-work/rust-cloud-native/05-wasm-filter-wasi
cargo build --target wasm32-wasi --release
```

## Verification

```bash
bash verify.sh
```
