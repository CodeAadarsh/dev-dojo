# WASI: The WebAssembly System Interface

> **Module 04 · Course 63** — WASI (WebAssembly System Interface) is what turns a pure computation sandbox into a system-level runtime. This module covers the capability model, file system access, clocks, sockets, the difference between WASI preview 1 and preview 2, and the distinction between reactor and command modules.

---

## Why WASI?

A WASM module has no syscalls. Without WASI, it cannot:
- Read or write files
- Get the current time
- Open a network socket
- Write to stdout
- Exit with a status code

WASI is a *standard set of host function imports* that runtimes (Wasmtime, WASMEdge, Wasmer, etc.) agree to provide. When a module imports `wasi_snapshot_preview1::fd_write`, any WASI-compliant runtime can run it.

This is WASM's "POSIX for the cloud" — except WASI is opt-in and capability-based, not ambient.

---

## The Capability Model

This is the core insight of WASI: **capabilities are not ambient**.

In POSIX, a process can open any file it has permission to read (DAC/MAC check at open time). In WASI, a module can only open files within *preopened directories* that the host explicitly handed to the module at startup:

```bash
wasmtime --dir=/tmp/data:/data my-module.wasm
```

This grants the module access to `/tmp/data` on the host, mapped as `/data` inside the WASM. The module cannot open `/etc/passwd`, `/proc/self/mem`, or anything outside the granted directories — not because of a filter, but because it has no capability to reach them.

This is *object-capability security*: the module's power is exactly the set of capabilities the host passed in. No ambient authority, no privilege escalation via environment.

### Capabilities in Wasmtime

```rust
let wasi_ctx = WasiCtxBuilder::new()
    .inherit_stdio()                      // grant: stdout/stderr from host
    .inherit_env()                        // grant: environment variables
    .preopened_dir(                       // grant: exactly this directory
        "/tmp/data",                      //   host path
        "/",                              //   WASM path
        DirPerms::READ | DirPerms::WRITE,
        FilePerms::READ | FilePerms::WRITE,
    )?
    .build();
```

Each `.preopened_dir()` call adds one directory capability. Without it, `open("/etc/passwd")` inside WASM returns `EBADF` — the fd for the root preopened dir was never granted.

---

## WASI Preview 1 (snapshot_preview1)

WASI preview 1 is the stable, widely deployed version. It maps roughly to a subset of POSIX via file descriptors:

```
Module name: "wasi_snapshot_preview1"
```

Key functions:

| Function | Description |
|----------|-------------|
| `fd_read(fd, iovs, iovs_len, nread)` | Read from an fd |
| `fd_write(fd, iovs, iovs_len, nwritten)` | Write to an fd |
| `fd_seek(fd, offset, whence, newoffset)` | Seek in an fd |
| `fd_close(fd)` | Close an fd |
| `path_open(dirfd, dirflags, path, oflags, fs_rights_base, fs_rights_inheriting, fdflags, opened_fd)` | Open a path relative to a preopened dir |
| `path_create_directory(dirfd, path)` | mkdir |
| `path_unlink_file(dirfd, path)` | unlink |
| `clock_time_get(clock_id, precision, time)` | Get current time |
| `environ_get(environ, environ_buf)` | Read environment variables |
| `args_get(argv, argv_buf)` | Read command-line arguments |
| `proc_exit(rval)` | Exit with status code |
| `sock_accept(fd, flags, result_fd)` | Accept a socket connection |

Notice: everything is relative to a dirfd that was preopened. `path_open` does not take an absolute path — it takes a preopened directory fd plus a relative path within it. The sandbox is enforced at the API level.

---

## WASI Preview 2 (WASIp2)

WASI preview 2 is the next-generation WASI built on the Component Model. Released in January 2024, it replaces the flat `wasi_snapshot_preview1` import namespace with a set of WIT interfaces:

```wit
package wasi:filesystem@0.2.0;
package wasi:sockets@0.2.0;
package wasi:clocks@0.2.0;
package wasi:http@0.2.0;
package wasi:random@0.2.0;
package wasi:cli@0.2.0;
```

Changes from preview 1:
- **Typed interfaces**: functions take records and variants, not raw integers.
- **Async-first**: I/O is built on the `wasi:io/streams` interface (pollable futures).
- **HTTP support**: `wasi:http/outgoing-handler` for client HTTP requests, `wasi:http/incoming-handler` for server.
- **Modular**: a runtime can implement only the capabilities it needs (e.g., just `wasi:clocks`, not `wasi:filesystem`).

A module compiled for WASIp2 is a *component*, not a core module. It cannot run on runtimes that only support preview 1.

Wasmtime supports both; WASMEdge is adding WASIp2 support incrementally.

---

## Command vs Reactor Modules

WASI defines two execution models:

### Command Module

A *command* is the standard model: the host calls `_start()` (or the `main` function exported as `_start`), it runs to completion, calls `proc_exit`, and that's it. This maps to a traditional CLI program.

```wat
(export "_start" (func $main))
```

```bash
wasmtime my-command.wasm arg1 arg2
```

Lifecycle: instantiate → call `_start` → module exits.

### Reactor Module

A *reactor* is meant to be called multiple times. It exports `_initialize()` to set up state, then exports named functions the host can call repeatedly. No `proc_exit` — the module lives as long as the host keeps its instance alive.

```wat
(export "_initialize" (func $init))
(export "handle_request" (func $handle))
```

Lifecycle: instantiate → call `_initialize` → call exported functions N times → host destroys instance.

Spin HTTP components are reactors: they handle one HTTP request per call to `handle`, using WASI HTTP interfaces.

---

## Reading a File with WASI (Rust)

```toml
# Cargo.toml
[lib]
crate-type = ["cdylib"]

[dependencies]
# No dependencies — std uses WASI behind the scenes
```

```rust
use std::fs;

#[no_mangle]
pub extern "C" fn read_and_print() {
    let content = fs::read_to_string("/data/hello.txt")
        .expect("failed to read /data/hello.txt");
    println!("{}", content);
}
```

Compile:
```bash
rustup target add wasm32-wasip1
cargo build --target wasm32-wasip1 --release
wasmtime --dir=/tmp/wasi-data:/data target/wasm32-wasip1/release/my_module.wasm
```

Rust's standard library has a WASI backend: `std::fs::read_to_string` compiles to `path_open` + `fd_read` calls against the preopened directory. The sandbox is transparent to application code.

---

## Clocks and Randomness

```rust
use std::time::{SystemTime, UNIX_EPOCH};

fn get_timestamp() -> u64 {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap()
        .as_millis() as u64
}
```

This compiles to `clock_time_get(REALTIME, ...)` in WASI preview 1. The runtime provides the actual clock value. Some runtimes allow you to inject a fake clock for deterministic testing.

Randomness maps to `random_get`, which fills a buffer from the host's CSPRNG. Deterministic runtimes can seed this for reproducible execution.

---

## WASI HTTP (Preview 2)

With WASIp2 and the `wasi:http` package:

```rust
// Built using the wasi:http/incoming-handler interface
use wasi::http::types::*;

#[no_mangle]
pub fn handle(request: IncomingRequest, response_out: ResponseOutparam) {
    let body = b"Hello from WASI HTTP\n";
    let response = OutgoingResponse::new(Fields::new());
    response.set_status_code(200).unwrap();
    let body_stream = response.body().unwrap();
    body_stream.write(body).unwrap();
    ResponseOutparam::set(response_out, Ok(response));
}
```

This is the same interface Spin uses under the hood. A host (Spin, Wasmtime with the HTTP support, or a Kubernetes WASM shim) provides `wasi:http/incoming-handler` calls for each HTTP request.

---

## Security: What WASI Cannot Do

By design, WASI has no:
- Raw syscall access (`syscall` instruction doesn't exist in WASM)
- `/proc` or `/sys` filesystem
- `fork()`/`exec()` (no process creation)
- `ptrace()` or memory inspection of the host
- Network socket creation by default (`wasi:sockets` must be granted)
- Dynamic linking of native libraries

A malicious WASM module cannot escape via kernel exploits because there are no kernel calls. The runtime is the only ABI surface.

---

## Key Takeaways

1. WASI is not ambient authority — every capability (file, clock, socket) is explicitly granted by the host.
2. `preopened_dir` is the only way a WASM module can access the filesystem; it cannot open absolute paths.
3. Preview 1 uses flat function imports (`wasi_snapshot_preview1`); preview 2 uses WIT component interfaces.
4. Command modules call `_start()` once and exit; reactor modules call `_initialize()` then handle calls repeatedly.
5. Rust's `std` has a WASI backend — `std::fs`, `std::net`, `std::time` all compile to WASI imports transparently.
6. No kernel calls = no kernel CVE attack surface. The security boundary is the runtime's ABI, not seccomp filters.

---

## Debugging WASI Programs

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `EBADF` when calling `open` or `std::fs` panics | Module tries to open a path outside the preopened directories, or no directory was preopened | Add `--dir=<host_path>:<wasm_path>` to the `wasmtime` command or add `.preopened_dir(...)` to `WasiCtxBuilder` |
| `proc_exit(1)` or program exits unexpectedly | A `.expect("...")` panicked because a file was not found or permissions were denied | Run with `RUST_BACKTRACE=1` and check stderr for the panic message |
| Module compiled for `wasm32-wasip1` fails on a preview-2-only runtime | Module uses preview-1 imports but runtime expects preview-2 interfaces | Use Wasmtime's preview1-to-preview2 adapter, or recompile targeting `wasm32-wasip2` |
| `clock_time_get` returns 0 or wrong time | Runtime was configured with a fake/mocked clock for deterministic testing | Use `WasiCtxBuilder::inherit_clocks()` in the embedding, or pass `--wall-clock` |
| `std::net` calls panic at runtime | WASI preview 1 does not include socket capability; sockets must be granted separately | Use WASI preview 2 `wasi:sockets` interface or use a framework like Spin that provides HTTP |
| Module is a command but host expects `handle_request` | Confusion between command model (`_start`) and reactor model (`_initialize` + handler export) | Add `(export "_initialize" ...)` and ensure crate-type is `cdylib`, not `bin` |
| Environment variables are empty inside WASM | `inherit_env()` not called on `WasiCtxBuilder` | Add `.inherit_env()` or `.env("KEY", "value")` to the WASI context builder |

### Diagnose each

```bash
# Verify a module uses WASI preview 1 imports
wasm-objdump -x my-module.wasm | grep "wasi_snapshot_preview1"

# Check which WASI interfaces a component uses (preview 2)
wasm-tools component wit my-component.wasm | grep "^import"

# Run with verbose output to see WASI activity
wasmtime --env RUST_LOG=debug my-module.wasm

# Test that a preopened directory is accessible
wasmtime --dir=/tmp/data:/data my-module.wasm
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain why `path_open` in WASI preview 1 takes a `dirfd` argument instead of an absolute path, and what security property this enforces.
2. Describe the difference between WASI preview 1 (`wasi_snapshot_preview1`) and preview 2 (WIT interfaces) — what namespace and type system does each use?
3. What is the difference between a WASI command module and a reactor module — which function does each export, and what does the host call?
4. Explain the object-capability model as implemented by `preopened_dir`: how does it differ from DAC/MAC file permissions in POSIX?
5. What happens if a module compiled for WASI calls `std::fs::read_to_string("/etc/passwd")` when no directory is preopened?
6. Name at least five WASI preview 1 functions and state what POSIX system call each corresponds to.
7. What two `WasiCtxBuilder` calls must you make before the module can read environment variables and access the filesystem?
8. Why does WASI have no `fork()`, `exec()`, or `ptrace()`, and what does this mean for the attack surface compared to a container?

➡ Next: Module 05 — Spin & Cloud WASM: Fermyon Spin Framework
