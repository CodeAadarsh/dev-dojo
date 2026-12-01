# Solution: Component Model WIT Interface

## Complete src/lib.rs

```rust
mod bindings;
use bindings::exports::dojo::greeter::greeter_api::Guest;

struct Component;

impl Guest for Component {
    fn greet(name: String) -> String {
        format!("Hello, {}!", name)
    }

    fn greet_many(names: Vec<String>) -> Vec<String> {
        names.into_iter().map(|n| format!("Hello, {}!", n)).collect()
    }
}

bindings::export!(Component with_types_in bindings);
```

## Steps

```bash
cd ~/.kube-dojo-work/webassembly-k8s/07-component-model-interface/

# Step 1: build once to generate the bindings module
cargo component build

# Step 2: check what bindings were generated
ls src/bindings.rs  # or look at the generated file

# Step 3: implement the Guest trait (replace src/lib.rs with the solution above)

# Step 4: build again
cargo component build

# Step 5: inspect the component
wasm-tools component wit target/wasm32-wasip1/debug/greeter.wasm
```

## Expected wasm-tools Output

```
package dojo:greeter@0.1.0;

interface greeter-api {
  greet: func(name: string) -> string;
  greet-many: func(names: list<string>) -> list<string>;
}

world greeter {
  export greeter-api;
}
```

## How cargo component Works

`cargo component` reads the `[package.metadata.component]` section in `Cargo.toml`, finds the WIT files in `wit/`, generates a `bindings.rs` file with Rust trait definitions, and compiles your code to a WASM *component* (not a core module).

The key difference from a regular `cdylib`: the output is wrapped in the Component Model's outer container format. The `wasm-tools component wit` command can read the embedded WIT back out of the binary.

## WIT to Rust Name Mapping

WIT uses `kebab-case`; Rust uses `snake_case`. `cargo component` translates:
- `greeter-api` → module `greeter_api`
- `greet-many` → fn `greet_many`
- `dojo:greeter` → module path `dojo::greeter`
