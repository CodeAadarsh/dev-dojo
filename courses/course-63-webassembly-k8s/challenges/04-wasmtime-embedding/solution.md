# Solution: Wasmtime Host Embedding

## TODO 1: The `log` Host Function

```rust
linker.func_wrap("env", "log", |mut caller: wasmtime::Caller<'_, Vec<String>>, ptr: i32, len: i32| {
    let mem = caller
        .get_export("memory")
        .and_then(|e| e.into_memory())
        .expect("WASM module must export 'memory'");
    let mut buf = vec![0u8; len as usize];
    mem.read(&caller, ptr as usize, &mut buf)
        .expect("memory read out of bounds");
    let msg = String::from_utf8_lossy(&buf).to_string();
    caller.data_mut().push(msg);
})?;
```

Key points:
- `Caller<'_, Vec<String>>` is the closure's first argument; `'_` is the lifetime, `Vec<String>` is the Store's host data type.
- `caller.get_export("memory")` retrieves the module's exported memory object.
- `mem.read(&caller, ptr as usize, &mut buf)` copies bytes from WASM linear memory into `buf`.
- `caller.data_mut().push(msg)` stores the log message in the host's Vec so the test can verify it.

## TODO 2: Calling the Exported `add` Function

```rust
let add = instance.get_typed_func::<(i32, i32), i32>(&mut store, "add")?;
let result = add.call(&mut store, (10, 32))?;
println!("add(10, 32) = {}", result);  // → 42
assert_eq!(result, 42);
```

Key points:
- `get_typed_func::<(Params...), Results>` is the type-safe API. The type parameters are tuples.
- `add.call(&mut store, (10, 32))` invokes the function with both arguments as a tuple.
- The result is `i32` directly — not a tuple since there is only one return value.

## Complete Working main.rs (replace the TODO sections)

After replacing both TODOs, `cargo test` should produce:

```
running 3 tests
test tests::test_add_via_wasm ... ok
test tests::test_log_host_function ... ok
test tests::test_mul_via_wasm ... ok

test result: ok. 3 passed; 0 failed
```
