#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/04-wasmtime-embedding"

echo "==> Setting up: Wasmtime Host Embedding"
mkdir -p "$WORK_DIR/src"

cat > "$WORK_DIR/Cargo.toml" << 'EOF'
[package]
name = "wasm-host"
version = "0.1.0"
edition = "2021"

[dependencies]
wasmtime = "24"
anyhow = "1"
EOF

# The WASM module WAT — has an import "env"/"log" and exports "add" and "mul"
# We embed it as bytes in the Rust source so cargo test is self-contained.
# Pre-computed wasm bytes for:
# (module
#   (import "env" "log" (func $log (param i32 i32)))
#   (memory 1)
#   (data (i32.const 0) "add called\00")
#   (func $add (param $a i32) (param $b i32) (result i32)
#     i32.const 0  i32.const 10  call $log
#     local.get $a local.get $b i32.add)
#   (func $mul (param $a i32) (param $b i32) (result i32)
#     local.get $a local.get $b i32.mul)
#   (export "add" (func $add))
#   (export "mul" (func $mul))
#   (export "memory" (memory 0)))

cat > "$WORK_DIR/src/main.rs" << 'RUSTEOF'
use anyhow::Result;
use wasmtime::{Engine, Linker, Module, Store};

// Pre-compiled WASM module bytes.
// The module imports "env"/"log"(ptr:i32,len:i32) and exports "add" and "mul".
// add(a,b) calls log("add called") then returns a+b.
// mul(a,b) returns a*b.
static WASM_BYTES: &[u8] = &[
    0x00, 0x61, 0x73, 0x6d, 0x01, 0x00, 0x00, 0x00,
    // Type section: 3 types
    // [0] () -> ()  (unused placeholder)
    // [1] (i32,i32) -> ()   for log import
    // [2] (i32,i32) -> i32  for add/mul
    0x01, 0x0d, 0x03,
      0x60, 0x00, 0x00,
      0x60, 0x02, 0x7f, 0x7f, 0x00,
      0x60, 0x02, 0x7f, 0x7f, 0x01, 0x7f,
    // Import section: env::log -> type[1]
    0x02, 0x0b, 0x01,
      0x03, 0x65, 0x6e, 0x76,  // "env"
      0x03, 0x6c, 0x6f, 0x67,  // "log"
      0x00, 0x01,               // func, type index 1
    // Function section: 2 functions -> type[2]
    0x03, 0x03, 0x02, 0x02, 0x02,
    // Memory section: 1 page
    0x05, 0x03, 0x01, 0x00, 0x01,
    // Export section: "add"->func[1], "mul"->func[2], "memory"->memory[0]
    0x07, 0x1b, 0x03,
      0x03, 0x61, 0x64, 0x64, 0x00, 0x01,
      0x03, 0x6d, 0x75, 0x6c, 0x00, 0x02,
      0x06, 0x6d, 0x65, 0x6d, 0x6f, 0x72, 0x79, 0x02, 0x00,
    // Data section: "add called\00" at offset 0
    0x0b, 0x0e, 0x01,
      0x00, 0x41, 0x00, 0x0b,  // active, offset i32.const 0
      0x0b, 0x61, 0x64, 0x64, 0x20, 0x63, 0x61, 0x6c, 0x6c, 0x65, 0x64, 0x00,
    // Code section: 2 function bodies
    0x0a, 0x14, 0x02,
      // add: i32.const 0, i32.const 10, call $log(0), local.get 0, local.get 1, i32.add, end
      0x0b, 0x00,
        0x41, 0x00,  // i32.const 0
        0x41, 0x0a,  // i32.const 10
        0x10, 0x00,  // call func[0] = log
        0x20, 0x00,  // local.get 0
        0x20, 0x01,  // local.get 1
        0x6a,        // i32.add
        0x0b,        // end
      // mul: local.get 0, local.get 1, i32.mul, end
      0x06, 0x00,
        0x20, 0x00,  // local.get 0
        0x20, 0x01,  // local.get 1
        0x6c,        // i32.mul
        0x0b,        // end
];

fn make_instance(engine: &Engine) -> Result<(Store<Vec<String>>, wasmtime::Instance)> {
    let module = Module::new(engine, WASM_BYTES)?;
    let mut linker: Linker<Vec<String>> = Linker::new(engine);

    // -------------------------------------------------------------------------
    // TODO 1: Register the "env"/"log" host function in the linker.
    //
    // The WASM module calls log(ptr: i32, len: i32) where ptr is an offset into
    // the module's linear memory and len is the byte count. Your implementation
    // must:
    //   1. Get the "memory" export from the caller using caller.get_export("memory")
    //      and unwrap it as a Memory.
    //   2. Read `len` bytes starting at `ptr` from the memory into a Vec<u8>.
    //   3. Convert to a String (UTF-8) and push it into the Store's data (Vec<String>).
    //
    // Signature:
    //   linker.func_wrap("env", "log", |mut caller: wasmtime::Caller<'_, Vec<String>>, ptr: i32, len: i32| {
    //       /* ... */
    //   })?;
    // -------------------------------------------------------------------------

    let mut store = Store::new(engine, Vec::<String>::new());
    let instance = linker.instantiate(&mut store, &module)?;
    Ok((store, instance))
}

fn main() -> Result<()> {
    let engine = Engine::default();
    let (mut store, instance) = make_instance(&engine)?;

    // -------------------------------------------------------------------------
    // TODO 2: Get the exported "add" function and call it with arguments (10, 32).
    //
    // Use: instance.get_typed_func::<(i32, i32), i32>(&mut store, "add")?
    // Then call it and print the result.
    // Expected result: 42
    // -------------------------------------------------------------------------

    let _ = (store, instance); // remove this line when you implement TODO 2
    Ok(())
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_add_via_wasm() -> Result<()> {
        let engine = Engine::default();
        let (mut store, instance) = make_instance(&engine)?;

        let add = instance.get_typed_func::<(i32, i32), i32>(&mut store, "add")?;
        let result = add.call(&mut store, (10, 32))?;
        assert_eq!(result, 42, "add(10, 32) should return 42");
        Ok(())
    }

    #[test]
    fn test_log_host_function() -> Result<()> {
        let engine = Engine::default();
        let (mut store, instance) = make_instance(&engine)?;

        // Calling add triggers the log host function inside WASM
        let add = instance.get_typed_func::<(i32, i32), i32>(&mut store, "add")?;
        add.call(&mut store, (1, 1))?;

        let logs = store.data();
        assert!(!logs.is_empty(), "log host function was never called — check your linker.func_wrap implementation");
        assert!(
            logs[0].contains("add called"),
            "first log message should contain 'add called', got: {:?}",
            logs[0]
        );
        Ok(())
    }

    #[test]
    fn test_mul_via_wasm() -> Result<()> {
        let engine = Engine::default();
        let (mut store, instance) = make_instance(&engine)?;

        let mul = instance.get_typed_func::<(i32, i32), i32>(&mut store, "mul")?;
        let result = mul.call(&mut store, (6, 7))?;
        assert_eq!(result, 42, "mul(6, 7) should return 42");
        Ok(())
    }
}
RUSTEOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Project: $WORK_DIR"
echo "    Source:  $WORK_DIR/src/main.rs"
echo ""
echo "    Implement the two TODO sections in src/main.rs, then:"
echo "    cd $WORK_DIR && cargo test"
echo "    When all 3 tests pass, run: bash verify.sh"
