# WAT Text Format: Writing WebAssembly by Hand

> **Module 02 · Course 63** — The WebAssembly text format (WAT) is the human-readable representation of a `.wasm` binary. Writing WAT by hand gives you direct control over every instruction and builds the intuition you need to read compiler output, debug WASM, and understand what high-level languages actually compile to.

---

## S-Expressions

WAT uses S-expression syntax: every construct is a parenthesized list where the first element names the construct.

```wat
(module
  (func $add (param $a i32) (param $b i32) (result i32)
    local.get $a
    local.get $b
    i32.add)
  (export "add" (func $add)))
```

This is the complete WAT for a module that exports one function `add(a, b) -> a+b`. Compile it:

```bash
wat2wasm add.wat -o add.wasm
wasmtime --invoke add add.wasm 3 5    # → 8
```

---

## Module Structure

```wat
(module
  (import ...)       ;; optional: host imports
  (memory ...)       ;; optional: linear memory
  (global ...)       ;; optional: global variables
  (data ...)         ;; optional: memory initializers
  (table ...)        ;; optional: function tables
  (func ...)         ;; function definitions
  (export ...))      ;; what the host can call
```

Order within the module matters for indices: all types are numbered, functions are numbered by their order of definition (then imports first). Named identifiers (`$name`) are WAT-level aliases that map to indices in the binary.

---

## Value Types

WASM has exactly four numeric types in the MVP:

| Type | Description |
|------|-------------|
| `i32` | 32-bit integer (also used as bool: 0 = false, non-zero = true) |
| `i64` | 64-bit integer |
| `f32` | 32-bit IEEE 754 float |
| `f64` | 64-bit IEEE 754 float |

The reference types proposal adds `funcref` and `externref`, but the numeric types are what you use for 99% of practical WASM.

---

## Functions and Locals

```wat
(func $factorial (param $n i32) (result i32)
  (local $acc i32)
  (local.set $acc (i32.const 1))
  (block $exit
    (loop $loop
      (br_if $exit (i32.le_s (local.get $n) (i32.const 1)))
      (local.set $acc (i32.mul (local.get $acc) (local.get $n)))
      (local.set $n   (i32.sub (local.get $n) (i32.const 1)))
      (br $loop)))
  (local.get $acc))
```

Key points:
- `(local $name type)` declares a function-local variable, zero-initialized.
- `local.get` / `local.set` / `local.tee` read, write, write-and-keep-on-stack.
- WASM uses a *stack machine*: instructions consume their operands from the stack and push results.
- Control flow uses *structured blocks*: `block`, `loop`, `if`, not arbitrary jumps.

---

## Stack Machine Mechanics

WASM is a typed stack machine. Each instruction has a type signature:

```
i32.add : [i32 i32] → [i32]   (pop two i32, push one i32)
i32.const 42 : [] → [i32]      (push 42)
local.get $x : [] → [i32]      (push value of $x, assuming $x:i32)
```

The validator proves the stack is type-correct at every point. You cannot pop from an empty stack or push the wrong type — the module fails validation, not at runtime.

A simple sequence:
```wat
i32.const 10   ;; stack: [10]
i32.const 20   ;; stack: [10, 20]
i32.add        ;; stack: [30]
```

---

## Control Flow Constructs

WASM has no `goto`. It has three structured control constructs:

### `block`
```wat
(block $b
  ...instructions...
  br $b          ;; branch to END of block (like break)
  ...instructions after br are unreachable...)
```
`br $b` inside a block jumps to the *end* of the block.

### `loop`
```wat
(loop $l
  ...instructions...
  br $l)         ;; branch to START of loop (like continue)
```
`br $l` inside a loop jumps to the *start* — this is the only way to loop.

### `if`
```wat
i32.const 1
(if
  (then
    i32.const 42)
  (else
    i32.const 0))
```

The condition is the top i32 on the stack. Non-zero = taken.

### Branch Instructions

| Instruction | Description |
|-------------|-------------|
| `br $label` | Unconditional branch |
| `br_if $label` | Branch if top of stack is non-zero |
| `br_table $l0 $l1 $lN $default` | Computed branch (switch) |
| `return` | Return from function |
| `unreachable` | Trap unconditionally (like `assert(false)`) |

---

## Linear Memory Operations

```wat
(module
  (memory 1)   ;; 1 page = 65536 bytes
  
  (func $store_and_load (result i32)
    ;; store value 42 at address 0
    i32.const 0      ;; address
    i32.const 42     ;; value
    i32.store        ;; mem[0..4] = 42

    ;; load it back
    i32.const 0      ;; address
    i32.load)        ;; push mem[0..4]

  (export "run" (func $store_and_load))
  (export "memory" (memory 0)))
```

Memory instructions:

```wat
i32.store offset=N align=M   ;; stack: [addr, value] → []
i32.load  offset=N align=M   ;; stack: [addr] → [value]
i32.store8                   ;; store low byte only
i32.load8_u                  ;; load byte, zero-extend
i32.load8_s                  ;; load byte, sign-extend
memory.size                  ;; push current size in pages
memory.grow                  ;; stack: [delta_pages] → [old_size or -1]
```

The `offset` is a *static* addition to the runtime address: `i32.load offset=4` loads from `address + 4`. This is how structs are accessed: base address on the stack, field offset in the instruction.

---

## Globals

```wat
(global $counter (mut i32) (i32.const 0))

(func $increment
  (global.set $counter
    (i32.add (global.get $counter) (i32.const 1))))

(export "increment" (func $increment))
(export "counter" (global $counter))
```

Globals can be mutable (`mut`) or immutable. Immutable globals can be imported from the host (useful for configuration constants). Mutable globals can be exported and read back by the host after calls.

---

## Data Section: Initializing Memory

```wat
(module
  (memory 1)
  (data (i32.const 0) "Hello, WASM!\00")  ;; write bytes at address 0

  (func $greet (result i32)
    i32.const 0)   ;; return pointer to string in memory

  (export "greet" (func $greet))
  (export "memory" (memory 0)))
```

The `data` segment copies bytes into linear memory at a specified offset when the module is instantiated. The host can then read the string by accessing the exported memory at the returned pointer.

This is how WASM modules pass strings to the host: they write to linear memory and return a `(pointer, length)` pair. The host reads bytes out of the exported memory object.

---

## Writing a Complete Example

A WAT module that:
1. Accepts a string pointer + length from the host
2. Counts non-zero bytes
3. Returns the count

```wat
(module
  (memory (import "env" "memory") 1)   ;; host provides memory

  (func $count_bytes
    (param $ptr i32) (param $len i32) (result i32)
    (local $i i32)
    (local $count i32)
    (local.set $i (i32.const 0))
    (local.set $count (i32.const 0))
    (block $exit
      (loop $loop
        (br_if $exit (i32.ge_u (local.get $i) (local.get $len)))
        (if (i32.ne
              (i32.load8_u
                (i32.add (local.get $ptr) (local.get $i)))
              (i32.const 0))
          (then
            (local.set $count (i32.add (local.get $count) (i32.const 1)))))
        (local.set $i (i32.add (local.get $i) (i32.const 1)))
        (br $loop)))
    (local.get $count))

  (export "count_bytes" (func $count_bytes)))
```

---

## WAT Folded vs Unfolded Syntax

Both are valid; the folded form is easier to read:

```wat
;; Unfolded (stack machine, explicit)
i32.const 10
i32.const 20
i32.add

;; Folded (tree notation, same binary result)
(i32.add (i32.const 10) (i32.const 20))
```

The WAT spec allows mixing both freely within the same function. `wat2wasm` accepts both.

---

## Key Takeaways

1. WAT is 1:1 with the binary; every WAT construct maps directly to binary sections.
2. WASM is a typed stack machine — the validator proves type correctness at every point.
3. Control flow is structured (block/loop/if) — no goto, no indirect jumps except `call_indirect`.
4. Linear memory is accessed via `i32.load`/`i32.store` with static offset; out-of-bounds traps.
5. Data sections initialize memory at instantiation time; strings pass as (ptr, len) pairs.
6. `memory.grow` returns -1 on failure, old size on success; always check the return value.

---

## Debugging WAT Compilation

Errors in WAT manifest at compile time (`wat2wasm`) or at runtime as traps.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `wat2wasm: type mismatch` | Stack has wrong type at an instruction (e.g., `i32.add` with an `f32` on the stack) | Trace through the instructions and verify the type stack at each step |
| `wat2wasm: expected i32, got nothing` | Popping from an empty stack | Add a `local.get` or `i32.const` before the instruction that needs an operand |
| `function body must end with correct type` | Function returns wrong type or nothing when a type is declared | Ensure the last value on the stack matches the `(result ...)` type |
| `RuntimeError: unreachable executed` | `unreachable` instruction hit, often from an unhandled branch path | Verify all `block`/`loop`/`if` paths push the declared result type |
| `memory.grow` returns -1 | Host or runtime refuses memory growth (maximum pages exceeded) | Declare a max in `(memory min max)` and check the return value of `memory.grow` before proceeding |
| `wasmtime --invoke` wrong argument count | Invoking an exported function with wrong number of args | Check the export's `(param ...)` types with `wasm-objdump -x` |
| `invalid label` or `unknown variable` | Named identifier (`$name`) not in scope | Check that locals and labels are spelled consistently and declared before use |
| Loop runs forever | `br $loop` without a `br_if $exit` guard before it | Add a conditional break that exits the loop when the termination condition is met |

### Diagnose each

```bash
# Compile and show detailed error location
wat2wasm --debug-names my.wat -o my.wasm 2>&1

# Run and capture trap message
wasmtime --invoke add my.wasm 3 5

# View all exports and their types
wasm-objdump -x my.wasm | grep -A5 "Export"

# Validate the compiled module
wasm-validate my.wasm
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Write the WAT for a module that exports a function `max(a i32, b i32) -> i32` returning the larger of two integers using an `if` block.
2. Explain how `br $b` inside a `block` differs from `br $l` inside a `loop` — what instruction does each jump to?
3. Describe the difference between folded and unfolded WAT syntax and explain why both produce identical binaries.
4. What does `memory.grow` return on success and on failure, and why must you always check the return value?
5. Explain how a string is passed from a WASM module to a host: what goes in the return value, and where is the data?
6. What happens if a WASM function's declared `(result i32)` does not match the actual stack state at the end of the function body?
7. Walk through how `i32.load offset=4` works: what address does it actually read from, and what happens if that address is out of bounds?
8. What is the purpose of the `data` section, and when does its content get copied into linear memory?

➡ Next: Module 03 — Wasmtime & WASMEdge: Embedding Runtimes and the Component Model
