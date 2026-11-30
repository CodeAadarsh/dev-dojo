# WASM Binary Inspection

A compiled `.wasm` binary is not a black box. The WABT toolkit's `wasm-objdump` tool can dissect it like `objdump` does for native ELF binaries. This challenge gives you a pre-built `.wasm` file and asks you to extract two specific facts from it.

## Mission

1. Run `bash setup.sh` — it creates `~/.kube-dojo-work/webassembly-k8s/02-wasm-binary-inspection/target.wasm`
2. Inspect the binary with `wasm-objdump`
3. Answer two questions by writing a `solution.txt` file in the same directory
4. Run `bash verify.sh`

## The Two Questions

**Q1: What are the first 4 magic bytes of the .wasm file (as a hex string with no spaces)?**

Hint: they are always the same for any valid `.wasm`. Refer to Module 01.

**Q2: How many functions does the module export?**

The Export section lists everything the module makes visible to the host.

## Writing Your Answers

Create the file `~/.kube-dojo-work/webassembly-k8s/02-wasm-binary-inspection/solution.txt` with exactly this format:

```
magic=<4 bytes as lowercase hex>
exported_functions=<count>
```

Example (with made-up values — do not copy):
```
magic=00616200
exported_functions=3
```

## Tools Required

- `wasm-objdump` — part of WABT: `brew install wabt`

## Useful Commands

```bash
# Inspect section headers
wasm-objdump -h target.wasm

# Show all details including exports
wasm-objdump -x target.wasm

# Hex dump the first 16 bytes
xxd target.wasm | head -1
```

## Why This Matters

Reading binary artifacts is a core skill for debugging WASM in production. When a component fails to instantiate, `wasm-objdump -x` tells you what imports it expects, what it exports, what memory it declares — all without source code. The magic bytes are also the first check any runtime does, and knowing them helps you recognize a corrupted or misidentified file immediately.
