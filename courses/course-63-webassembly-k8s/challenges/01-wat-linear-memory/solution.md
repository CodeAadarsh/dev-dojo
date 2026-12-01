# Solution: WAT Linear Memory Store & Load

## Correct WAT Implementation

```wat
(module
  (memory 1)

  (func $roundtrip (result i32)
    ;; store 0xDEAD (57005) at address 0
    i32.const 0        ;; address
    i32.const 57005    ;; value (0xDEAD)
    i32.store          ;; mem[0..4] = 57005

    ;; load it back from address 0
    i32.const 0        ;; address
    i32.load           ;; push mem[0..4]
  )

  (export "roundtrip" (func $roundtrip))
  (export "memory" (memory 0))
)
```

## Why It Works

`i32.store` is a stack machine instruction with signature `[i32 i32] → []`:
- It pops the value (57005) from the stack
- It pops the address (0) from the stack
- It writes 4 bytes at address 0 in linear memory (little-endian)

`i32.load` has signature `[i32] → [i32]`:
- It pops the address (0) from the stack
- It reads 4 bytes from linear memory at that address
- It pushes the loaded value

The function's result type is `i32` and the loaded value is left on the stack at the end, so it is implicitly returned.

## Compile and Run

```bash
wat2wasm solution.wat -o solution.wasm
wasmtime --invoke roundtrip solution.wasm
# → 57005
```

## What 0xDEAD Is

`0xDEAD = 57005` in decimal. It is a classic debug sentinel value. In a hex dump of the memory after the store, you would see:
```
00000000: AD DE 00 00 ...
```
Little-endian: the low byte (0xAD) comes first, then 0xDE, then two zero bytes.
