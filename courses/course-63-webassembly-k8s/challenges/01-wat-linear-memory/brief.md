# WAT Linear Memory Store & Load

You have read about WAT's linear memory model in Module 02. Now prove it by writing a WAT module that uses `i32.store` and `i32.load` to round-trip an integer through linear memory.

## Mission

1. Edit the WAT template at `~/.kube-dojo-work/webassembly-k8s/01-wat-linear-memory/solution.wat`
2. Implement the function `roundtrip` so that it:
   - Stores the value `0xDEAD` (57005 decimal) at byte address 0 in linear memory
   - Loads the value back from address 0
   - Returns it as the function result
3. Compile the WAT to WASM with `wat2wasm`
4. Run the verifier: `bash verify.sh`

## Rules of Engagement

- Do not use any imports — only the linear memory declared by the module itself
- The function signature is fixed: `(func $roundtrip (result i32))`
- Do not change the export name `"roundtrip"`

## Why This Matters

Passing data between WASM functions and between WASM and the host almost always goes through linear memory. Strings, structs, arrays — they are all written at some offset in the linear memory byte array and the other side reads them. This exercise makes the read/write cycle concrete.

## WAT Skeleton

The template at `~/.kube-dojo-work/webassembly-k8s/01-wat-linear-memory/solution.wat` looks like this:

```wat
(module
  (memory 1)

  (func $roundtrip (result i32)
    ;; store 0xDEAD (57005) at address 0
    ;; YOUR CODE HERE

    ;; load it back from address 0
    ;; YOUR CODE HERE
  )

  (export "roundtrip" (func $roundtrip))
  (export "memory" (memory 0))
)
```

Replace both comment blocks with the correct WAT instructions.

## Tools Required

- `wat2wasm` — part of the WABT toolkit: `brew install wabt`
- `wasmtime` — WASM runtime: `brew install wasmtime` or `curl https://wasmtime.dev/install.sh -sSf | bash`

## Expected Output

```bash
wasmtime --invoke roundtrip solution.wasm
# → 57005
```

If the output is `57005`, your store/load is correct. Run `bash verify.sh` for the official check.
