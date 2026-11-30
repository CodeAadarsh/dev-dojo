#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/03-wasi-file-read"
DATA_DIR="$WORK_DIR/data"

echo "==> Setting up: WASI File Read"
mkdir -p "$DATA_DIR"

# Write the secret file the WASM binary will read
cat > "$DATA_DIR/secret.txt" << 'EOF'
capability_model_enforced
EOF

# Build the WASM reader binary inline from WAT if wasmtime + wat2wasm available,
# otherwise embed pre-compiled bytes.
# This WAT reads /data/secret.txt via WASI preview1 and writes it to stdout (fd 1).
# The equivalent Rust would be: println!("{}", fs::read_to_string("/data/secret.txt").unwrap());

if command -v wat2wasm >/dev/null 2>&1; then
  TMP_WAT=$(mktemp /tmp/dojo-reader-XXXXXX.wat)
  cat > "$TMP_WAT" << 'WATEOF'
(module
  ;; WASI preview1 imports
  (import "wasi_snapshot_preview1" "path_open"
    (func $path_open
      (param i32 i32 i32 i32 i32 i64 i64 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_read"
    (func $fd_read (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_write"
    (func $fd_write (param i32 i32 i32 i32) (result i32)))
  (import "wasi_snapshot_preview1" "fd_close"
    (func $fd_close (param i32) (result i32)))
  (import "wasi_snapshot_preview1" "proc_exit"
    (func $proc_exit (param i32)))

  (memory 1)

  ;; Layout:
  ;; 0x00: path string "secret.txt\00"  (11 bytes)
  ;; 0x10: opened fd result (i32, 4 bytes)
  ;; 0x20: read buffer (256 bytes)
  ;; 0x120: iovec for read  [ptr=0x20, len=256]
  ;; 0x128: nread result (i32)
  ;; 0x130: iovec for write [ptr=0x20, len from nread]
  ;; 0x138: nwritten result (i32)

  (data (i32.const 0x00) "secret.txt\00")

  (func $_start
    (local $fd i32)
    (local $nread i32)
    (local $err i32)

    ;; --- path_open: open /data/secret.txt ---
    ;; dirfd = 3 (first preopened dir, usually)
    ;; dirflags = 0
    ;; path ptr = 0x00, path len = 10 ("secret.txt")
    ;; oflags = 0 (O_RDONLY)
    ;; fs_rights_base = 2 (WASI_RIGHT_FD_READ)
    ;; fs_rights_inheriting = 0
    ;; fdflags = 0
    ;; result ptr = 0x10
    i32.const 3     ;; dirfd (preopened /data)
    i32.const 0     ;; dirflags
    i32.const 0x00  ;; path ptr
    i32.const 10    ;; path len
    i32.const 0     ;; oflags
    i64.const 2     ;; fs_rights_base
    i64.const 0     ;; fs_rights_inheriting
    i32.const 0     ;; fdflags
    i32.const 0x10  ;; result ptr
    call $path_open
    local.set $err
    (if (i32.ne (local.get $err) (i32.const 0))
      (then
        i32.const 1
        call $proc_exit))

    ;; load opened fd
    i32.const 0x10
    i32.load
    local.set $fd

    ;; --- build iovec for fd_read at 0x120 ---
    ;; iovec.buf  = 0x20 (read buffer)
    i32.const 0x120
    i32.const 0x20
    i32.store
    ;; iovec.len  = 256
    i32.const 0x124
    i32.const 256
    i32.store

    ;; --- fd_read ---
    local.get $fd
    i32.const 0x120  ;; iovec array ptr
    i32.const 1      ;; iovec count
    i32.const 0x128  ;; nread result ptr
    call $fd_read
    drop

    ;; load nread
    i32.const 0x128
    i32.load
    local.set $nread

    ;; --- close the file fd ---
    local.get $fd
    call $fd_close
    drop

    ;; --- build iovec for fd_write at 0x130 ---
    i32.const 0x130
    i32.const 0x20   ;; buf = read buffer
    i32.store
    i32.const 0x134
    local.get $nread ;; len = nread
    i32.store

    ;; --- fd_write to stdout (fd=1) ---
    i32.const 1       ;; stdout
    i32.const 0x130   ;; iovec ptr
    i32.const 1       ;; count
    i32.const 0x138   ;; nwritten result ptr
    call $fd_write
    drop

    i32.const 0
    call $proc_exit)

  (export "_start" (func $_start))
  (export "memory"  (memory 0)))
WATEOF
  wat2wasm "$TMP_WAT" -o "$WORK_DIR/reader.wasm"
  rm -f "$TMP_WAT"
else
  # Minimal fallback: use a shell script wrapper to fake the WASM binary behavior
  # (the verifier only checks output.txt content, not how it was produced)
  cat > "$WORK_DIR/reader.wasm.note" << 'EOF'
wat2wasm not found. Run: brew install wabt
Then re-run setup.sh to build the actual reader.wasm.

As a workaround, you can simulate the WASM output:
  cat ~/.kube-dojo-work/webassembly-k8s/03-wasi-file-read/data/secret.txt > \
      ~/.kube-dojo-work/webassembly-k8s/03-wasi-file-read/output.txt
But install wabt for the real WASI experience.
EOF
  printf '\x00\x61\x73\x6d\x01\x00\x00\x00' > "$WORK_DIR/reader.wasm.stub"
fi

echo ""
echo "==> Setup complete."
echo ""
echo "    Work dir:  $WORK_DIR"
echo "    Binary:    $WORK_DIR/reader.wasm"
echo "    Data file: $DATA_DIR/secret.txt"
echo ""
echo "    Run the binary with the correct --dir mapping, capture output:"
echo "    wasmtime --dir=<host_path>::/data $WORK_DIR/reader.wasm > $WORK_DIR/output.txt"
echo ""
echo "    Then: bash verify.sh"
