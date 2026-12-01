# Module 06 — WASM Compilation

## Why WASM?

WebAssembly is not just for browsers. The `wasm32-wasi` target gives you a portable, sandboxed, capability-based runtime that:

- Runs the same binary on any CPU architecture
- Isolates untrusted plugins without containers or VMs
- Starts in microseconds (no container spin-up overhead)
- Fits Kubernetes sidecar filters, OPA-like policy engines, and plugin systems

Rust is the dominant WASM production language because it has no garbage collector (no GC pause in the sandbox) and ships `no_std` easily.

---

## 1. The WASM Targets

| Target | Host API | Use Case |
|---|---|---|
| `wasm32-unknown-unknown` | None — raw WASM | Browser (via JS glue), custom runtimes |
| `wasm32-wasi` | WASI preview1 | Server-side plugins, CLI tools, wasmtime |
| `wasm32-wasip2` | WASI preview2 (component model) | Composable components (emerging) |

Add the target:

```bash
rustup target add wasm32-wasi
rustup target add wasm32-unknown-unknown
```

Build:

```bash
cargo build --target wasm32-wasi --release
# Output: target/wasm32-wasi/release/my_crate.wasm
```

---

## 2. `wasm-pack` for Browser-Targeted WASM

`wasm-pack` wraps compilation for `wasm32-unknown-unknown`, runs `wasm-bindgen` to generate JS/TS bindings, and optionally runs `wasm-opt` to minimize the binary:

```bash
cargo install wasm-pack
wasm-pack build --target web           # for <script type="module">
wasm-pack build --target bundler       # for webpack/vite
wasm-pack build --target nodejs        # for Node.js require()
```

---

## 3. `wasm-bindgen`

`wasm-bindgen` generates the FFI glue between Rust WASM and JavaScript. Mark exported functions with `#[wasm_bindgen]`:

```rust
use wasm_bindgen::prelude::*;

#[wasm_bindgen]
pub fn greet(name: &str) -> String {
    format!("Hello, {name}!")
}

#[wasm_bindgen]
pub struct Counter {
    value: i32,
}

#[wasm_bindgen]
impl Counter {
    #[wasm_bindgen(constructor)]
    pub fn new() -> Counter { Counter { value: 0 } }

    pub fn increment(&mut self) { self.value += 1; }

    pub fn value(&self) -> i32 { self.value }
}
```

The generated JS:

```javascript
import init, { greet, Counter } from './my_crate.js';
await init();
console.log(greet("world"));
const c = new Counter();
c.increment();
console.log(c.value());
```

---

## 4. Host Function Calls (WASI System Interface)

WASI provides a capability-based set of syscalls. With `wasm32-wasi`, your Rust code can use:

```rust
use std::fs;
use std::io::{self, Write};

fn main() {
    // These compile to WASI syscalls
    let content = fs::read_to_string("input.txt").unwrap();
    let upper = content.to_uppercase();
    io::stdout().write_all(upper.as_bytes()).unwrap();
}
```

The WASI runtime (wasmtime, wasmer, WasmEdge) grants capabilities at startup — the module cannot access files it was not granted access to, regardless of what the Rust code tries.

---

## 5. Embedding WASM with `wasmtime`

`wasmtime` is Bytecode Alliance's production WASM runtime — used in AWS Lambda, Cloudflare Workers, and Fastly:

```toml
[dependencies]
wasmtime = "21"
```

```rust
use wasmtime::*;

fn main() -> anyhow::Result<()> {
    let engine = Engine::default();
    let module = Module::from_file(&engine, "plugin.wasm")?;
    let mut store = Store::new(&engine, ());
    let instance = Instance::new(&mut store, &module, &[])?;

    // Call an exported function: fn transform(ptr: i32, len: i32) -> i32
    let transform = instance.get_typed_func::<(i32, i32), i32>(&mut store, "transform")?;

    // Write input into WASM linear memory
    let memory = instance.get_memory(&mut store, "memory").unwrap();
    let input = b"hello world";
    memory.write(&mut store, 0, input)?;

    let result_len = transform.call(&mut store, (0, input.len() as i32))?;
    println!("Result length: {result_len}");

    Ok(())
}
```

### Wasmtime Linker and WASI

For modules that use WASI syscalls, wire WASI into the linker:

```rust
use wasmtime_wasi::WasiCtxBuilder;

let wasi = WasiCtxBuilder::new()
    .inherit_stdio()
    .preopened_dir(Dir::open_ambient_dir("./data", ambient_authority())?, ".")
    .build();

let mut store = Store::new(&engine, wasi);
wasmtime_wasi::add_to_linker(&mut linker, |s| s)?;
```

---

## 6. Embedding with `wasmer`

`wasmer` is an alternative runtime with a different API style and support for more backends (Cranelift, LLVM, Singlepass):

```toml
[dependencies]
wasmer = "4"
```

```rust
use wasmer::{imports, Instance, Module, Store, Value};

let mut store = Store::default();
let module = Module::from_file(&store, "plugin.wasm")?;
let import_object = imports! {};
let instance = Instance::new(&mut store, &module, &import_object)?;

let add = instance.exports.get_function("add")?;
let result = add.call(&mut store, &[Value::I32(1), Value::I32(2)])?;
println!("{:?}", result[0]);
```

---

## 7. Inspecting WASM Modules

```bash
# Install wabt (WebAssembly Binary Toolkit)
brew install wabt

# List exports
wasm-objdump -x my_module.wasm | grep Export

# Disassemble to WAT text format
wasm2wat my_module.wasm -o my_module.wat

# Check for WASI imports
wasm-objdump -x my_module.wasm | grep Import
```

---

## 8. Optimizing WASM Binaries

```bash
# Install wasm-opt (part of binaryen)
brew install binaryen

# Optimize for size
wasm-opt -Oz input.wasm -o output.wasm

# Optimize for speed
wasm-opt -O3 input.wasm -o output.wasm
```

For the smallest possible binaries with `wasm32-unknown-unknown`:

```toml
[profile.release]
opt-level = "s"      # optimize for size
lto = true
strip = "debuginfo"
```

---

## 9. WASM Component Model (Preview 2)

The Component Model (WASI preview 2) allows composing WASM modules with typed interfaces defined in WIT (WebAssembly Interface Types):

```wit
// counter.wit
package example:counter;

interface counter {
    increment: func(by: u32) -> u32;
}

world counter-world {
    export counter;
}
```

```bash
# Generate Rust bindings from WIT
cargo install wit-bindgen-cli
wit-bindgen rust --world counter-world counter.wit
```

This is the future of WASM modularity but tooling is still maturing. Use WASI preview 1 (`wasm32-wasi`) for production today.

---

## Summary

| Tool/Target | Purpose |
|---|---|
| `wasm32-wasi` | Server-side plugins, CLI tools, capability-sandboxed modules |
| `wasm32-unknown-unknown` | Browser or custom runtime; no WASI syscalls |
| `wasm-pack` | Browser-ready bundles with JS/TS bindings |
| `wasm-bindgen` | Ergonomic Rust ↔ JS interop macros |
| `wasmtime` | Production WASM runtime; used in cloud platforms |
| `wasmer` | Alternative runtime; multiple compiler backends |
| `wasm-objdump` | Inspect exports, imports, and structure |
| `wasm-opt` | Optimize binary size and speed post-compile |

**Next:** Module 07 covers writing a Kubernetes operator in Rust using the kube-rs crate.
