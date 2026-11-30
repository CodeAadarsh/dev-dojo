#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/webassembly-k8s/07-component-model-interface"

echo "==> Setting up: Component Model WIT Interface"
mkdir -p "$WORK_DIR/wit"
mkdir -p "$WORK_DIR/src"

cat > "$WORK_DIR/wit/world.wit" << 'EOF'
package dojo:greeter@0.1.0;

interface greeter-api {
    greet: func(name: string) -> string;
    greet-many: func(names: list<string>) -> list<string>;
}

world greeter {
    export greeter-api;
}
EOF

cat > "$WORK_DIR/Cargo.toml" << 'EOF'
[package]
name = "greeter"
version = "0.1.0"
edition = "2021"

[lib]
crate-type = ["cdylib"]

[dependencies]
wit-bindgen = "0.30"

[package.metadata.component]
package = "dojo:greeter"
EOF

# Scaffold with placeholder — learner must implement
cat > "$WORK_DIR/src/lib.rs" << 'EOF'
// Generated bindings will be in the `bindings` module after `cargo component build`
// Run: cargo component build --target wasm32-wasip1
// Then implement the Guest trait below.

// Uncomment and implement after running cargo component build once:
// mod bindings;
// use bindings::exports::dojo::greeter::greeter_api::Guest;
// struct Component;
// impl Guest for Component {
//     fn greet(name: String) -> String {
//         todo!()
//     }
//     fn greet_many(names: Vec<String>) -> Vec<String> {
//         todo!()
//     }
// }
// bindings::export!(Component with_types_in bindings);
EOF

echo ""
echo "==> Setup complete."
echo ""
echo "    Project: $WORK_DIR"
echo "    WIT:     $WORK_DIR/wit/world.wit"
echo "    Source:  $WORK_DIR/src/lib.rs"
echo ""
echo "    1. Install cargo-component: cargo install cargo-component"
echo "    2. Build once to generate bindings: cd $WORK_DIR && cargo component build"
echo "    3. Implement the Guest trait in src/lib.rs"
echo "    4. Build again: cargo component build"
echo "    5. Inspect: wasm-tools component wit target/wasm32-wasip1/debug/greeter.wasm"
echo "    6. Verify: bash verify.sh"
