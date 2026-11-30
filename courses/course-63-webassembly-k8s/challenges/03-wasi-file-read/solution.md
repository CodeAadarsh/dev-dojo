# Solution: WASI File Read via Preopened Directory

## Correct Command

```bash
WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/03-wasi-file-read"

wasmtime \
  --dir="$WORK_DIR/data"::/data \
  "$WORK_DIR/reader.wasm" \
  > "$WORK_DIR/output.txt"
```

## Why This Works

The `--dir=<host_path>::<guest_path>` flag tells Wasmtime:
- Make `$WORK_DIR/data` on the host visible inside the WASM as `/data`
- The WASM sees `secret.txt` at `/data/secret.txt`

The WASM binary calls `path_open` with dirfd=3 (the first preopened directory, which is `/data`) and path `secret.txt`. Wasmtime resolves this to the host path `$WORK_DIR/data/secret.txt`.

## What Happens Without --dir

```bash
wasmtime "$WORK_DIR/reader.wasm"
# error[0x2]: failed to open "/data/secret.txt": capability not found
```

The module gets no preopened directories. When it tries `path_open(3, ...)`, there is no fd 3 — the preopened dir was never granted. `path_open` returns `WASI_EBADF`. The module exits non-zero.

## Wasmtime --dir Syntax

```bash
# Map host /tmp/mydata to WASM /data
wasmtime --dir=/tmp/mydata::/data

# Legacy syntax (host path same as guest path)
wasmtime --dir=/tmp/mydata

# Multiple directories
wasmtime --dir=/tmp/input::/input --dir=/tmp/output::/output
```

The `::` separator is Wasmtime 20+. Older versions use `=` or just list the host path.
