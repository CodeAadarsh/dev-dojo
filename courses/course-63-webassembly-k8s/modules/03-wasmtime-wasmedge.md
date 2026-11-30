# Wasmtime & WASMEdge: Embedding Runtimes and the Component Model

> **Module 03 · Course 63** — Wasmtime and WASMEdge are production-grade WASM runtimes. This module covers how to embed them in Rust, Go, and Python, how the Component Model raises WASM from a stack machine to a typed interface system, and what WASM interface types mean for language-agnostic composition.

---

## Runtime Landscape

| Runtime | Maintained by | Strengths |
|---------|--------------|-----------|
| Wasmtime | Bytecode Alliance (Mozilla, Fastly, Intel) | Spec compliance, Cranelift JIT, production Rust embedding |
| WASMEdge | CNCF sandbox | Kubernetes focus, containerd integration, AI/GGML extensions |
| Wasmer | Wasmer Inc. | LLVM + Cranelift + Singlepass; npm publishing |
| V8 (Node.js) | Google | Browser compat, SpiderMonkey JIT |
| wasm-micro-runtime (WAMR) | Intel | Embedded / IoT, AOT compilation to native |

For cloud and Kubernetes workloads, Wasmtime and WASMEdge are the dominant choices.

---

## Wasmtime: Rust Embedding

Add to `Cargo.toml`:
```toml
[dependencies]
wasmtime = "24"
wasmtime-wasi = "24"
anyhow = "1"
```

### Minimal host: call an exported function

```rust
use wasmtime::*;

fn main() -> anyhow::Result<()> {
    let engine = Engine::default();
    let module = Module::from_file(&engine, "add.wasm")?;
    let mut store = Store::new(&engine, ());
    let instance = Instance::new(&mut store, &module, &[])?;
    let add = instance.get_typed_func::<(i32, i32), i32>(&mut store, "add")?;
    let result = add.call(&mut store, (3, 5))?;
    println!("add(3, 5) = {}", result);
    Ok(())
}
```

Three concepts:
- **Engine**: global JIT configuration, shared across modules.
- **Module**: compiled (JIT-ed) WASM; reusable, thread-safe.
- **Store**: per-instance state — memory, globals, host data. Never shared between threads.
- **Instance**: a live instantiation of a module inside a store.

### Providing host functions (imports)

The module's imports must be satisfied before instantiation. Use `Linker`:

```rust
let mut linker = Linker::new(&engine);

linker.func_wrap("env", "log", |mut caller: Caller<'_, ()>, ptr: i32, len: i32| {
    let mem = caller.get_export("memory")
        .and_then(|e| e.into_memory())
        .expect("no exported memory");
    let mut buf = vec![0u8; len as usize];
    mem.read(&caller, ptr as usize, &mut buf).unwrap();
    println!("[wasm] {}", String::from_utf8_lossy(&buf));
})?;

linker.module(&mut store, "", &module)?;
let instance = linker.instantiate(&mut store, &module)?;
```

`Caller<'_, T>` gives the host function access to the store (and thus the module's memory and exports) during the call.

---

## Wasmtime: WASI Support

```rust
use wasmtime_wasi::{WasiCtx, WasiCtxBuilder, preview1::WasiPreview1Ctx};

let wasi_ctx = WasiCtxBuilder::new()
    .inherit_stdio()
    .preopened_dir("/tmp/data", "/", DirPerms::all(), FilePerms::all())?
    .build();

let mut store = Store::new(&engine, wasi_ctx);
// linker needs WASI functions linked in
wasmtime_wasi::preview1::add_to_linker_sync(&mut linker, |s| s)?;
```

`WasiCtxBuilder` is where the capability model lives: `preopened_dir` grants access to exactly one directory on the host, mapped to a path the WASM sees. The WASM cannot escape this sandbox.

---

## Wasmtime: Go Embedding

Using `github.com/bytecodealliance/wasmtime-go`:

```go
engine := wasmtime.NewEngine()
store := wasmtime.NewStore(engine)
module, err := wasmtime.NewModuleFromFile(engine, "add.wasm")
instance, err := wasmtime.NewInstance(store, module, []wasmtime.AsExtern{})
add := instance.GetFunc(store, "add")
result, err := add.Call(store, int32(3), int32(5))
fmt.Println(result) // 8
```

The Go API mirrors the Rust API. Types are `int32` / `int64` / `float32` / `float64` corresponding to WASM's `i32 i64 f32 f64`.

---

## Wasmtime: Python Embedding

```python
from wasmtime import Store, Module, Instance, Engine

engine = Engine()
store = Store(engine)
module = Module.from_file(engine, "add.wasm")
instance = Instance(store, module, [])
add = instance.exports(store)["add"]
print(add(store, 3, 5))  # 8
```

Same concepts, Python syntax. Useful for scripting and testing WASM modules.

---

## WASMEdge: Rust Embedding

```rust
use wasmedge_sdk::{
    config::{CommonConfigOptions, ConfigBuilder},
    VmBuilder, WasmValue,
};

let config = ConfigBuilder::new(CommonConfigOptions::default()).build()?;
let vm = VmBuilder::new()
    .with_config(config)
    .build()?;

vm.register_module_from_file("add", "add.wasm")?;
let result = vm.run_func(Some("add"), "add", [WasmValue::from_i32(3), WasmValue::from_i32(5)])?;
println!("{}", result[0].to_i32()); // 8
```

WASMEdge's API is more object-oriented than Wasmtime's. It supports WASI and also includes:
- **wasmedge-tensorflow**: TensorFlow Lite inference inside WASM
- **wasmedge-socket**: POSIX socket API extension for networking
- **wasmedge-process**: host process execution
- **GGML/llama.cpp plugin**: running LLMs inside a WASM sandbox

---

## The Component Model

The MVP WASM module works at the byte/integer level. Passing a string means passing `(ptr: i32, len: i32)` and copying bytes. This is error-prone and not portable across different memory layouts.

The **Component Model** (a Bytecode Alliance spec, now merged) adds:
1. **WIT (WASM Interface Types)**: a language for describing component interfaces
2. **Component binary format** (magic byte `0x00 0x61 0x73 0x6d 0x0d 0x00 0x01 0x00`)
3. **Canonical ABI**: how high-level types (strings, lists, records, variants) are lowered to core WASM
4. **Composition**: linking components together without a host language

A WIT interface:
```wit
package example:greeter@0.1.0;

interface greet-api {
    greet: func(name: string) -> string;
}

world greeter {
    export greet-api;
}
```

This says: a component implementing `world greeter` must export a function `greet` that takes a `string` and returns a `string`. No pointer arithmetic — the Component Model's canonical ABI handles that at the boundary.

---

## WIT Type System

WIT has rich types:

```wit
interface types-example {
    record point { x: f32, y: f32 }
    
    variant shape {
        circle(f32),
        rectangle(point),
        triangle(tuple<point, point, point>),
    }

    type matrix = list<list<f32>>;

    compute-area: func(s: shape) -> result<f32, string>;
}
```

| WIT Type | Description |
|---------|-------------|
| `bool` | Boolean |
| `u8/u16/u32/u64/s8/s16/s32/s64` | Unsigned/signed integers |
| `f32/f64` | Floats |
| `string` | UTF-8 string |
| `list<T>` | Dynamically sized sequence |
| `tuple<T1, T2, ...>` | Fixed-size heterogeneous tuple |
| `option<T>` | Optional value |
| `result<T, E>` | Success or error |
| `record { field: type, ... }` | Struct |
| `variant { case(T), ... }` | Tagged union / enum |

---

## Building a Component with `cargo component`

```bash
cargo install cargo-component
cargo component new --lib greeter
# edit src/lib.rs to implement the WIT interface
cargo component build
# produces target/wasm32-wasip1/debug/greeter.wasm
wasm-tools component wit greeter.wasm  # inspect exported WIT
```

The resulting `.wasm` is a *component*, not a core module. Tools like `wasm-tools compose` can link two components together without writing any glue code.

---

## Inspecting a Component

```bash
# Show the WIT of a compiled component
wasm-tools component wit my-component.wasm

# Compose two components: a service uses an implementation
wasm-tools compose service.wasm -d implementation.wasm -o composed.wasm

# Validate a component
wasm-tools validate --features component-model my-component.wasm
```

---

## Key Takeaways

1. Wasmtime's three main objects are Engine (global), Store (per-instance state), and Instance (live module).
2. `Linker` satisfies imports; the host provides functions via `func_wrap`, not raw function pointers.
3. `Caller<'_, T>` is how a host function accesses the guest's memory during a call.
4. WASMEdge adds non-standard extensions (TF Lite, GGML) that go beyond the WASI spec.
5. The Component Model eliminates manual pointer arithmetic for strings and complex types.
6. WIT is the interface definition language; `cargo component` builds WIT-annotated Rust into components.
7. Components can be composed with `wasm-tools compose` without host-language glue code.
