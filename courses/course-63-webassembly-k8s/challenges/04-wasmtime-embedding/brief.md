# Wasmtime Host Embedding

Embedding Wasmtime in a Rust host program is how you build plugins, sandboxed functions, and policy engines on WASM. This challenge gives you a Rust scaffold with two incomplete sections — you must fill them in to make the tests pass.

## Mission

1. Run `bash setup.sh` — it creates a Rust project at `~/.kube-dojo-work/webassembly-k8s/04-wasmtime-embedding/`
2. Open `src/main.rs` and implement the two marked sections
3. Run `bash verify.sh` — it runs `cargo test` and checks all tests pass

## What the Scaffold Does

The scaffold has a WASM module (compiled inline) that exports two functions:
- `add(i32, i32) -> i32`
- `mul(i32, i32) -> i32`

And it imports one host function:
- `env::log(ptr: i32, len: i32)` — the host must log a message by reading from WASM linear memory

Your job:
1. **Implement the `log` host function** in the `Linker` — it must read the string from WASM memory and print it
2. **Call the exported `add` function** using `get_typed_func` and verify it returns the correct result

## The Two TODOs in src/main.rs

```rust
// TODO 1: provide the "env"/"log" import
// The function receives (ptr: i32, len: i32) where ptr points into WASM linear memory
// Read the bytes from the caller's exported "memory" and print them with println!
linker.func_wrap("env", "log", /* YOUR IMPLEMENTATION HERE */)?;

// TODO 2: call the exported "add" function
// Use instance.get_typed_func::<(i32, i32), i32>(&mut store, "add")
// Call it with arguments (10, 32) and assert the result equals 42
/* YOUR CODE HERE */
```

## Tools Required

- `rustup` with `wasm32-wasip1` target: `rustup target add wasm32-wasip1`
- `cargo` and `rustc`
- `wasmtime` crate (added in Cargo.toml already)

## Running Tests

```bash
cd ~/.kube-dojo-work/webassembly-k8s/04-wasmtime-embedding/
cargo test
```

All three tests must pass:
- `test_add_via_wasm` — calls the WASM add function
- `test_mul_via_wasm` — calls the WASM mul function
- `test_log_host_function` — verifies the host log function is called

## Key Concepts

- `Linker::func_wrap` registers a host function that the WASM module can call
- `Caller<'_, T>` inside the closure gives you access to the store and the module's exports
- `get_typed_func::<(Params), Result>` gets a strongly-typed handle to an exported function
- The WASM memory is accessed via `Memory::read` after getting it from `caller.get_export("memory")`
