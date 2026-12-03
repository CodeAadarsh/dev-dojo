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

## Debugging WASM Compilation

WASM failures span build toolchain issues, runtime capability mismatches, and binary size problems.

| Symptom | Likely cause | Fix |
|---|---|---|
| WASM binary is several MB; too large for edge deployment | Debug symbols included; LTO and size optimization disabled | Build `--release`; set `opt-level = "s"` and `lto = true`; run `wasm-opt -Oz` |
| `wasm-pack build` fails with "crate-type must include cdylib" | Library crate type not configured for WASM | Add `crate-type = ["cdylib"]` under `[lib]` in `Cargo.toml` |
| `wasmtime Module::from_file` returns an error on a valid `.wasm` | WASM compiled for wrong target (`wasm32-unknown-unknown` vs `wasm32-wasi`) | Verify target with `wasm-objdump -x`; use the target that matches the runtime's expectations |
| JS cannot call Rust function; TypeError: "not a function" | `#[wasm_bindgen]` macro missing or function not marked as exported | Add `#[wasm_bindgen]` to every exported function; rebuild with `wasm-pack build` |
| WASI module cannot read files even with the correct path | Capability not granted at runtime startup | Pass `--dir=.` to wasmtime or configure `WasiCtxBuilder::preopened_dir` with the correct path |
| Memory-bound computation runs but returns corrupt output | WASM linear memory read/write offset calculated incorrectly | Verify pointer arithmetic; use bounds checks around `memory.write`; use `memory.data_unchecked_mut` only within known bounds |
| `wasm-opt` optimization removes an exported function | Function not marked for export at link time | Ensure `#[wasm_bindgen]` or `#[no_mangle]` is present; pass `--preserve-exports` to wasm-opt |

### Diagnose each

```bash
# Inspect WASM module exports and imports
brew install wabt
wasm-objdump -x target/wasm32-wasi/release/my_module.wasm | grep -E "Export|Import"

# Compare binary size before and after wasm-opt
ls -lh target/wasm32-wasi/release/my_module.wasm
wasm-opt -Oz target/wasm32-wasi/release/my_module.wasm -o optimized.wasm
ls -lh optimized.wasm

# Disassemble to WAT text format for inspection
wasm2wat target/wasm32-wasi/release/my_module.wasm | grep -E "func|export|import" | head -30

# Run module with wasmtime and grant file access
wasmtime --dir=. target/wasm32-wasi/release/my_binary.wasm
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the three Rust WASM compilation targets, describe what host API each has access to, and name the production use case for each.
2. Describe the WASI capability model: what it means for file access, and how the runtime grants capabilities at startup rather than trusting the module's own requests.
3. Explain what `wasm-pack build --target web` produces and which files are needed to call Rust functions from a browser.
4. Describe how `wasmtime` runs a WASM module: how the Engine, Module, Store, and Instance relate to each other.
5. Explain how data is passed between a Rust host and a WASM guest via linear memory and why you must write bytes to a known offset before calling the WASM function.
6. Describe what `wasm-opt -Oz` does and why running it after `cargo build --release` is recommended for production deployments.
7. Explain the WASM Component Model's WIT interface definition and state why WASI preview 1 (`wasm32-wasi`) is recommended for production today.
8. State two reasons Rust is the dominant language for production WASM modules compared to Go or other GC languages.

➡ Next: Module 7 — Kubernetes Operator in Rust
