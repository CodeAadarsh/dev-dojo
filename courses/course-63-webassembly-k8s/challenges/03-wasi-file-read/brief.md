# WASI File Read via Preopened Directory

The WASI capability model means a WASM module can only read files in directories explicitly granted by the host runtime. This challenge makes you experience that sandbox boundary: the binary works only if you give it the right `--dir` flag.

## Mission

1. Run `bash setup.sh` — it creates the WASM binary and the input file in `~/.kube-dojo-work/webassembly-k8s/03-wasi-file-read/`
2. Run the WASM binary with `wasmtime`, granting access to the data directory
3. The binary reads `/data/secret.txt` and prints its contents to stdout
4. Capture the output to `output.txt` in the work directory
5. Run `bash verify.sh`

## The WASM Binary

The pre-built binary at `~/.kube-dojo-work/webassembly-k8s/03-wasi-file-read/reader.wasm` does exactly one thing:
- Opens `/data/secret.txt` via WASI filesystem
- Reads all its contents
- Prints them to stdout

It was compiled from Rust using `--target wasm32-wasip1`.

## Running It

The key is the `--dir` flag. WASI's capability model requires you to map a host directory into the WASM's view of the filesystem:

```bash
wasmtime --dir=<host_path>::<wasm_path> reader.wasm
```

The binary looks for the file at `/data/secret.txt`. You need to map the host directory containing `secret.txt` to the WASM path `/data`.

## Capturing Output

```bash
wasmtime --dir=<correct_mapping> reader.wasm > output.txt
```

The verifier checks `output.txt` contains the expected content.

## What Happens Without the Right --dir

```bash
# Wrong: no directory grant
wasmtime reader.wasm
# → error: failed to open "/data/secret.txt": capability not found

# Wrong: wrong path mapping
wasmtime --dir=/tmp::/data reader.wasm
# → error: failed to open "/data/secret.txt": no such file or directory
```

Understanding the error messages is part of the challenge.

## Why This Matters

In Kubernetes, WASM Pods receive their filesystem capabilities through the containerd shim configuration, not through the Pod spec's `volumeMounts` (at least in current implementations). Understanding how `--dir` works in development translates directly to understanding why the shim configuration must list preopened directories explicitly.
