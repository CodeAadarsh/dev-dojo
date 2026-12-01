# Solution: WASM String Filter

## Complete `src/main.rs`

```rust
use std::io::{self, BufRead, Write};

fn main() {
    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    for line in stdin.lock().lines() {
        let line = line.expect("failed to read line");
        let reversed: Vec<&str> = line.split_ascii_whitespace().rev().collect();
        let result = reversed.join(" ").to_uppercase();
        writeln!(out, "{}", result).expect("write failed");
    }
    out.flush().expect("flush failed");
}
```

## Build Command

```bash
cargo build --target wasm32-wasi --release
```

Output: `target/wasm32-wasi/release/wasm-filter.wasm`

## Why `BufWriter` + Explicit Flush

WASI stdout is buffered. Without `flush()`, the last bytes may not be written before the process exits. `BufWriter` batches write syscalls for performance; `flush()` drains the buffer.

## How WASI Entry Points Work

A `wasm32-wasi` binary compiled from a `main()` function automatically exports `_start`. The WASI runtime calls `_start` to begin execution. This is equivalent to the C `main()` entry point convention.

## Testing Without wasmtime

```bash
# Install wasmtime
curl https://wasmtime.dev/install.sh -sSf | bash

# Run with piped input
echo "hello world foo" | wasmtime target/wasm32-wasi/release/wasm-filter.wasm
# Expected: FOO WORLD HELLO
```

## Inspecting Exports

```bash
brew install wabt   # provides wasm-objdump
wasm-objdump -x target/wasm32-wasi/release/wasm-filter.wasm | grep Export
```
