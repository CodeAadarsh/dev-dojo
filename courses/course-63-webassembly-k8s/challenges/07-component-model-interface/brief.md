# Component Model WIT Interface

The Component Model's WIT (WASM Interface Types) lets you define a typed interface that any language can implement or consume — without manual pointer arithmetic. This challenge has you implement a WIT interface in Rust, compile it to a WASM component, and verify the exports match the spec.

## Mission

1. Run `bash setup.sh` — it creates a Rust project scaffold with a WIT file
2. Implement the interface in `src/lib.rs`
3. Compile with `cargo component build`
4. Run `bash verify.sh`

## The WIT Interface (created by setup.sh)

```wit
package dojo:greeter@0.1.0;

interface greeter-api {
    greet: func(name: string) -> string;
    greet-many: func(names: list<string>) -> list<string>;
}

world greeter {
    export greeter-api;
}
```

Your Rust code must implement:
- `greet(name: &str) -> String` — return `"Hello, {name}!"`
- `greet_many(names: Vec<String>) -> Vec<String>` — return a list where each entry is `"Hello, {name}!"`

## Tools Required

- `cargo-component`: `cargo install cargo-component`
- Rust with `wasm32-wasip1` target: `rustup target add wasm32-wasip1`
- `wasm-tools`: `cargo install wasm-tools`

## Project Layout

```
07-component-model-interface/
  wit/world.wit       ← the interface spec
  src/lib.rs          ← implement this
  Cargo.toml
```

## cargo component Scaffolding

```bash
cd ~/.kube-dojo-work/webassembly-k8s/07-component-model-interface/
cargo component build
```

`cargo component` reads the WIT file and generates Rust bindings in the `bindings` module. Your `lib.rs` must implement the generated trait.

## Verifying the Component

```bash
wasm-tools component wit target/wasm32-wasip1/debug/greeter.wasm
```

The output should show the `greeter-api` interface with both functions exported.

## Expected verify.sh Behavior

The verifier runs `wasm-tools component wit` on the compiled component and checks:
1. The output mentions `greeter-api`
2. The output mentions `greet`
3. The output mentions `greet-many` or `greet_many`
