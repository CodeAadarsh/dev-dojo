# Challenge: Lifetime Puzzle

## Objective

The scaffold in `~/.kube-dojo-work/rust-cloud-native/01-lifetime-puzzle/` contains a Rust project that **does not compile**. The code defines a `Cache<'a>` struct that holds a string slice and two methods that return derived references. The lifetime annotations are wrong in three places.

Your job: fix the lifetimes so that `cargo build` succeeds and `cargo test` passes all tests.

## Rules

- Do not change function signatures in ways that alter their semantics (e.g., do not replace `&str` returns with owned `String`).
- Do not use `clone()` or `String::from()` to work around lifetime issues.
- Do not change the test file.

## Background

Re-read Module 01, sections 3–4 (Lifetime Annotations and Elision Rules) before starting. The three broken annotations follow patterns covered there.

## Setup

```bash
cd ~/.kube-dojo-work/rust-cloud-native/01-lifetime-puzzle
bash setup.sh   # or run from the challenge directory
```

After setup, the project is at:

```
~/.kube-dojo-work/rust-cloud-native/01-lifetime-puzzle/
├── Cargo.toml
└── src/
    └── lib.rs
```

## Verification

Once all tests pass:

```bash
bash verify.sh
```

The flag is printed on success.
