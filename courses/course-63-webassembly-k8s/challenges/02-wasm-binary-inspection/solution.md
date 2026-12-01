# Solution: WASM Binary Inspection

## Finding the Magic Bytes

```bash
xxd target.wasm | head -1
# 00000000: 0061 736d 0100 0000 ...
```

The first 4 bytes are `00 61 73 6d` — `\0asm` in ASCII. In a continuous hex string with no spaces: `0061736d`.

This is defined in the WASM spec as the magic number. Any valid `.wasm` file has these exact 4 bytes at offset 0. If you see `7f454c46` (ELF magic) or anything else, the file is not a WASM module.

## Counting Exported Functions

```bash
wasm-objdump -x target.wasm
```

Output (relevant section):
```
Export[4]:
 - func[0] <add> -> "add"
 - func[1] <sub> -> "sub"
 - func[2] <mul> -> "mul"
 - memory[0] -> "memory"
```

Three functions are exported: `add`, `sub`, `mul`. The fourth export is `memory` — which is a memory export, not a function. So `exported_functions=3`.

## solution.txt Content

```
magic=0061736d
exported_functions=3
```

## Why Memory Is Exported Too

Exporting the memory object (`(export "memory" (memory 0))`) lets the host read and write the module's linear memory directly. This is how most WASM host interfaces work for string passing: the WASM writes a string into memory and returns its address, the host reads bytes out of the exported memory object at that address.
