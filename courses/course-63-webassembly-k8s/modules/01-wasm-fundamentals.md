# WASM Fundamentals: Binary Format, Linear Memory, and the Sandbox Model

> **Module 01 · Course 63** — Before running WASM anywhere, you need to understand what a `.wasm` file actually is. This module covers the binary encoding, section layout, the linear memory model, and why the sandbox is structurally different from a container.

---

## What Is a WebAssembly Module?

A `.wasm` file is a portable binary instruction format with a tightly defined structure. It is not a native binary — it has no syscalls, no kernel ABI, no shared libraries. It is a self-contained stream of typed instructions that a *runtime* (Wasmtime, WASMEdge, V8, etc.) compiles or interprets. The runtime is the boundary.

The key properties:
- **Sandboxed by default.** A WASM module cannot access memory outside its own linear memory region, cannot make syscalls, cannot open files, cannot do network I/O — unless the host runtime explicitly *imports* those capabilities.
- **Portable.** The same `.wasm` runs on x86-64, ARM64, RISC-V — compiled once, run anywhere the runtime supports.
- **Deterministic.** Given the same inputs and linear memory state, execution is deterministic (excluding floats with NaN propagation edge cases).

---

## The Magic Number

Every valid `.wasm` file starts with exactly 8 bytes:

```
00 61 73 6d  01 00 00 00
```

- Bytes 0–3: magic (`\0asm` in ASCII — `0x00 0x61 0x73 0x6d`)
- Bytes 4–7: version (`1` in little-endian 32-bit — `0x01 0x00 0x00 0x00`)

If the first 4 bytes are not `\0asm`, the runtime rejects the module immediately. Version is currently always `1`. The Component Model uses a different layer byte: bytes 4-7 are `0x0a 0x00 0x01 0x00` for a component vs `0x01 0x00 0x00 0x00` for a core module (`0x0a` is layer, `0x01` is version).

---

## Section Layout

After the 8-byte header, the binary is a sequence of *sections*. Each section has:
- 1-byte **section ID**
- **LEB128-encoded** byte length
- **section payload**

| ID | Name | Purpose |
|----|------|---------|
| 0  | Custom | Debug info, name section, DWARF |
| 1  | Type | Function type signatures |
| 2  | Import | Imports from the host (functions, memory, tables, globals) |
| 3  | Function | Maps function index → type index |
| 4  | Table | Indirect function call tables (used by `call_indirect`) |
| 5  | Memory | Linear memory declarations |
| 6  | Global | Mutable/immutable global variables |
| 7  | Export | Exports exposed to the host |
| 8  | Start | Optional entry point function (called after instantiation) |
| 9  | Element | Table initializers |
| 10 | Code | Function bodies (locals + instructions) |
| 11 | Data | Linear memory initializers |
| 12 | DataCount | Count of data segments (MVPv2) |

Sections must appear in order by ID (except Custom, which can appear anywhere). A minimal `add(i32, i32) → i32` module has: Type (1), Function (3), Export (7), Code (10).

---

## LEB128 Encoding

Sizes and indices inside WASM are encoded as *unsigned LEB128* (Little-Endian Base-128). This is a variable-length integer encoding:

- Each byte contributes 7 bits of the integer.
- If the high bit of a byte is `1`, more bytes follow.
- If the high bit is `0`, this is the last byte.

```
Value 300 (0x12C):
  Binary:    1_0010_1100
  Split 7:   0000010  0101100
  Reversed:  0101100  0000010
  High bit:  1101100  0000010
  Bytes:     0xAC     0x02
```

This matters for tooling: if you hex-dump a `.wasm` and see `AC 02`, that is a size/index of 300.

---

## Linear Memory

WASM has exactly one addressable memory (in the MVP; the multi-memory proposal adds more). Linear memory is:
- A contiguous byte array, starting at address 0
- Sized in *pages* of 65,536 bytes (64 KiB)
- Declared by the Memory section: `(memory 1)` = 1 page = 64 KiB initial
- Optionally bounded: `(memory 1 4)` = min 1 page, max 4 pages
- Grown at runtime via `memory.grow` instruction

There are four memory instructions:

| Instruction | Description |
|-------------|-------------|
| `i32.load` | Load 4 bytes from linear memory, return i32 |
| `i32.store` | Store 4 bytes at address |
| `i32.load8_u` | Load 1 byte, zero-extend to i32 |
| `i32.store8` | Store low byte of i32 |

All memory accesses carry an *alignment hint* and a *static offset*:
```wat
i32.load offset=4 align=4   ;; load from (address + 4), hint aligned to 4 bytes
```

A memory access that goes outside `[0, memory_size_in_bytes)` traps — it does not corrupt adjacent memory or the host process. This is the structural sandbox: out-of-bounds is a trap, not a segfault.

---

## Tables and `call_indirect`

A *table* is an array of function references. Tables enable:
- C-style function pointers (compiled from C → WASM)
- Dynamic dispatch in OOP compilers

The `call_indirect` instruction takes a runtime integer index into the table, looks up the function, type-checks it, and calls it. If the index is out of bounds or the type does not match, it traps. This is safer than raw function pointers in native code.

---

## The Sandbox Model vs Containers

| Property | Container | WASM Module |
|----------|-----------|-------------|
| Isolation unit | Linux namespace + cgroup | Runtime-enforced memory boundary |
| Shared kernel | Yes (host kernel) | No kernel calls; runtime is the ABI |
| Syscalls | Filtered by seccomp | None by default; WASI provides a subset |
| Startup time | 50–500 ms (image pull aside) | 1–15 ms (JIT or AOT-compiled) |
| Memory footprint | Tens of MB (glibc, OS libs) | As low as 1–5 MB (module + runtime overhead) |
| Mutable filesystem | Yes (overlay FS) | No filesystem unless WASI `--dir` capability granted |
| Escape risk | Kernel vulnerability, namespace escape | Host ABI surface; much smaller attack surface |

Containers share the host kernel — a kernel CVE can affect all containers. WASM modules do not call the kernel at all; the runtime mediates everything. The attack surface is the runtime's ABI, which is orders of magnitude smaller than the Linux syscall table.

---

## Imports and Exports

Imports are capabilities the host must provide before the module can be instantiated:
```wat
(import "wasi_snapshot_preview1" "fd_write"
  (func $fd_write (param i32 i32 i32 i32) (result i32)))
```

The first string is the *module name*, second is the *name*. The runtime must supply a matching function. If any import is unsatisfied, instantiation fails — the module cannot run. This is the capability model at the binary level.

Exports are what the module exposes to the host:
```wat
(export "add" (func $add))
(export "memory" (memory 0))
```

The host calls exported functions by name. Only exported symbols are accessible; everything else is internal.

---

## Tools for Inspection

| Tool | Purpose |
|------|---------|
| `wasm-objdump -h` | Print section headers and sizes |
| `wasm-objdump -d` | Disassemble code section |
| `wasm-objdump -x` | Print all section details |
| `wat2wasm` | Compile `.wat` text format to `.wasm` |
| `wasm2wat` | Decompile `.wasm` back to `.wat` |
| `wasm-validate` | Validate a `.wasm` for spec compliance |
| `wasmtime` | Run a `.wasm` with WASI support |

Install via `cargo install wasm-tools` or `brew install wabt`.

---

## Key Takeaways

1. The first 8 bytes of every valid `.wasm` are `00 61 73 6d 01 00 00 00`.
2. Sections appear in order; Type section must precede Function and Code.
3. Linear memory is a sandboxed byte array; out-of-bounds access traps, never corrupts.
4. Memory is sized in 64 KiB pages; `memory.grow` expands it at runtime.
5. The sandbox is structural — no syscalls means no kernel attack surface, not just a filtered one.
6. Imports are unsatisfied capabilities; the module cannot instantiate if the host does not provide them.

---

## Debugging WASM Binary Issues

Symptoms come from the runtime rejecting the module, trapping at runtime, or the host failing to instantiate the module correctly.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `Error: invalid magic number` or `magic bytes mismatch` | File is not a valid WASM binary (may be a WAT file, corrupted, or a native ELF) | Verify with `xxd file.wasm \| head -1`; first 4 bytes must be `00 61 73 6d` |
| `Error: failed to parse: unexpected end of section` | Truncated `.wasm` file or wrong LEB128 length field | Reconstruct the binary; check that all sections are complete with `wasm-validate` |
| `Error: unknown import: "env" "log"` | Module imports a host function the runtime does not provide | Add the import to the `Linker` before instantiation |
| `RuntimeError: unreachable` at runtime | `unreachable` instruction executed, or a trap (OOB memory, integer divide-by-zero) | Use `wasm-objdump -d` to find the `unreachable`; add bounds checks in source |
| `RuntimeError: memory access out of bounds` | Load/store address + offset exceeds linear memory size | Increase linear memory declaration or add bounds check before the access |
| `Error: type mismatch in import` | The host provides a function with wrong type signature | Match the import signature in `(import ...)` exactly |
| `Instance fails: unresolved import` | Module imports a function/memory but `Linker` does not provide it | List all module imports with `wasm-objdump -x`; ensure all are linked |

### Diagnose each

```bash
# Check if a file is valid WASM
wasm-validate my-module.wasm

# List all imports a module requires
wasm-objdump -x my-module.wasm | grep -A2 "Import"

# Disassemble to find the trap location
wasm-objdump -d my-module.wasm | grep -n "unreachable"

# Check magic bytes
xxd my-module.wasm | head -1
# Should show: 00000000: 0061 736d 0100 0000 ....
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Recite the 8 magic bytes at the start of every valid `.wasm` file and explain what each group of 4 means.
2. List at least six section types in order of their ID (0–10), and state the purpose of each.
3. Explain how LEB128 encodes the value 300 and why WASM uses variable-length integers.
4. Describe the linear memory model: how is it sized, what happens on out-of-bounds access, and how is it grown?
5. Contrast WASM's sandbox with a container's isolation — specifically what does "no syscalls by default" mean for security?
6. Explain what happens if a module's imports are not satisfied by the host at instantiation time.
7. Walk through what `call_indirect` does and why it traps on type mismatch rather than branching to wrong code.
8. Name two tools you would use to inspect a `.wasm` file's section headers and disassemble its code section.

➡ Next: Module 02 — WAT Text Format: Writing WebAssembly by Hand
