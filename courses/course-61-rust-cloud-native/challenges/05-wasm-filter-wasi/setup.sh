#!/usr/bin/env bash
# Setup for challenge 05-wasm-filter-wasi
set -euo pipefail

SLUG="05-wasm-filter-wasi"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
mkdir -p "$WORK/src"

# Ensure the wasm32-wasi target is available
if ! rustup target list --installed 2>/dev/null | grep -q "wasm32-wasi"; then
  echo "Adding wasm32-wasi target..."
  rustup target add wasm32-wasi
fi

cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "wasm-filter"
version = "0.1.0"
edition = "2021"

[[bin]]
name = "wasm-filter"
path = "src/main.rs"
EOF

# Provide a stub main.rs that does NOT do the right transformation yet.
cat > "$WORK/src/main.rs" << 'EOF'
use std::io::{self, BufRead, Write};

fn main() {
    // TODO: Read all lines from stdin.
    // For each line:
    //   1. Split on ASCII whitespace into words
    //   2. Reverse the order of words
    //   3. Join with a single space and uppercase the whole string
    //   4. Println the result
    // Flush stdout before exiting.

    let stdin = io::stdin();
    let stdout = io::stdout();
    let mut out = io::BufWriter::new(stdout.lock());

    for line in stdin.lock().lines() {
        let line = line.expect("failed to read line");
        // Replace this placeholder with the real transformation:
        let result = line.clone();  // TODO: reverse words and uppercase
        writeln!(out, "{}", result).expect("write failed");
    }
    out.flush().expect("flush failed");
}
EOF

echo "Setup complete: $WORK"
echo ""
echo "Next steps:"
echo "  1. Implement the TODO in src/main.rs"
echo "  2. cargo build --target wasm32-wasi --release"
echo "  3. bash verify.sh"