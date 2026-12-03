# Module 03 — Error Handling Patterns

## The Goal: Errors as Types

In Rust, errors are values. There is no exception unwinding stack; there is no `try/catch`. A fallible function returns `Result<T, E>`, and the caller decides what to do. This design has three consequences that differ from Java/Go:

1. Every error propagation is explicit and auditable.
2. The error type carries structured information — you can `match` on it.
3. The compiler forces you to handle errors; they cannot be silently swallowed.

---

## 1. The `?` Operator

`?` is syntactic sugar for: "if this is `Err(e)`, convert `e` to the function's error type and return early; otherwise unwrap the `Ok(v)`."

```rust
fn read_name(path: &str) -> Result<String, io::Error> {
    let mut file = File::open(path)?;   // returns Err(io::Error) if it fails
    let mut contents = String::new();
    file.read_to_string(&mut contents)?;
    Ok(contents.trim().to_owned())
}
```

The conversion step uses the `From` trait: `?` calls `From::from(e)` to convert the error to the function's declared error type. This is the fundamental hook for composing error types.

---

## 2. Defining Custom Errors with `thiserror`

`thiserror` is a derive macro that generates `Display`, `Error`, and `From` implementations from annotated enum variants:

```rust
use thiserror::Error;

#[derive(Debug, Error)]
pub enum ConfigError {
    #[error("config file not found: {path}")]
    NotFound { path: PathBuf },

    #[error("config file is invalid YAML: {0}")]
    ParseError(#[from] serde_yaml::Error),

    #[error("missing required key: {0}")]
    MissingKey(String),

    #[error("I/O error reading config")]
    Io(#[from] io::Error),
}
```

The `#[from]` attribute generates the `From<serde_yaml::Error> for ConfigError` implementation, so `?` works automatically in functions returning `Result<_, ConfigError>`.

**When to use `thiserror`:** Library crates and production services where callers need to programmatically distinguish error variants (e.g., retry on `Io`, fail fast on `ParseError`).

---

## 3. `anyhow` for Application Code

`anyhow::Error` is a boxed, type-erased error type that works with any `Error + Send + Sync + 'static`. Use it in binary crates and application code where you care about the error message, not the type:

```rust
use anyhow::{Context, Result};

fn load_config(path: &str) -> Result<Config> {
    let raw = fs::read_to_string(path)
        .with_context(|| format!("reading config from {path}"))?;

    let config: Config = serde_yaml::from_str(&raw)
        .context("parsing config YAML")?;

    Ok(config)
}
```

`.context("...")` wraps the error with an additional message, building a human-readable chain:

```
Error: reading config from /etc/app/config.yaml
Caused by:
    No such file or directory (os error 2)
```

**When to use `anyhow`:** `main()`, CLI tools, test helpers, integration tests — anywhere the error only needs to be displayed to a human, not matched programmatically.

---

## 4. The `From` Trait for Error Composition

When a function's error type needs to encompass multiple underlying error types, `From` is the bridge:

```rust
#[derive(Debug, thiserror::Error)]
pub enum AppError {
    #[error("database error")]
    Db(#[from] sqlx::Error),

    #[error("HTTP error: {0}")]
    Http(#[from] reqwest::Error),

    #[error("validation failed: {field}")]
    Validation { field: String },
}

async fn create_user(req: Request) -> Result<User, AppError> {
    let data = validate(req)?;      // ValidationError → AppError via From (or manual)
    let user = db.insert(data).await?;  // sqlx::Error → AppError via From
    Ok(user)
}
```

The rule: `From<A> for B` + `?` operator = automatic conversion from `A` to `B` at every `?` point.

---

## 5. Error Taxonomy for APIs

A well-designed API error type maps cleanly to HTTP status codes or gRPC status codes:

```rust
#[derive(Debug, thiserror::Error)]
pub enum ApiError {
    #[error("not found: {resource} {id}")]
    NotFound { resource: &'static str, id: Uuid },   // 404

    #[error("unauthorized")]
    Unauthorized,                                     // 401

    #[error("validation failed")]
    Validation(Vec<FieldError>),                      // 422

    #[error("rate limit exceeded, retry after {retry_after_secs}s")]
    RateLimit { retry_after_secs: u32 },              // 429

    #[error("internal error")]
    Internal(#[from] anyhow::Error),                  // 500
}

impl ApiError {
    pub fn status_code(&self) -> StatusCode {
        match self {
            Self::NotFound { .. }     => StatusCode::NOT_FOUND,
            Self::Unauthorized        => StatusCode::UNAUTHORIZED,
            Self::Validation(_)       => StatusCode::UNPROCESSABLE_ENTITY,
            Self::RateLimit { .. }    => StatusCode::TOO_MANY_REQUESTS,
            Self::Internal(_)         => StatusCode::INTERNAL_SERVER_ERROR,
        }
    }
}
```

This pattern — a typed enum for client-facing errors, `anyhow::Error` box for internal errors, and an `Into<Internal>` via `From` — is used at scale in production Rust services.

---

## 6. The `Error` Trait and Source Chains

The standard `Error` trait:

```rust
pub trait Error: Debug + Display {
    fn source(&self) -> Option<&(dyn Error + 'static)> { None }
}
```

`source()` returns the underlying cause, enabling error chain traversal. `thiserror`'s `#[source]` and `#[from]` attributes wire this automatically.

To walk the full chain:

```rust
fn print_chain(e: &dyn Error) {
    eprintln!("error: {e}");
    let mut src = e.source();
    while let Some(cause) = src {
        eprintln!("  caused by: {cause}");
        src = cause.source();
    }
}
```

---

## 7. `Box<dyn Error>` vs Concrete Types

| Strategy | Use When |
|---|---|
| `Box<dyn Error + Send + Sync>` | Prototyping; heterogeneous errors with no match needed |
| `anyhow::Error` | Application code; human-readable chains; `?` works everywhere |
| `thiserror` enum | Library crates; callers need to match on variants |
| `impl Error + 'static` in `Err` | Zero-allocation enum with `no_std` support |

---

## 8. `unwrap`, `expect`, and `panic!`

`unwrap()` and `expect("msg")` both panic on `Err`/`None`. Use them **only** in:
- Tests (`assert!(...)` already panics, so `unwrap` is consistent)
- Proof-of-concept code you will not ship
- Truly unreachable error paths where a panic IS the right response

In production code, every `unwrap()` is a silent `panic!` time bomb. `expect("msg")` is marginally better because it gives context. Neither is a substitute for `?`.

**`todo!()`, `unimplemented!()`, `unreachable!()`:** These panic macros are semantically richer than `panic!` and are acceptable in stubs during development. Ship none.

---

## 9. Error Handling in `main`

`main` can return `Result<(), Box<dyn Error>>`. Rust will print the error and exit with code 1:

```rust
fn main() -> Result<(), Box<dyn std::error::Error>> {
    let config = load_config("/etc/app/config.yaml")?;
    run(config)?;
    Ok(())
}
```

For richer control (exit codes, logging before exit, structured error output), handle errors explicitly:

```rust
fn main() {
    if let Err(e) = run() {
        eprintln!("fatal: {e:#}");   // {:#} prints anyhow chain
        std::process::exit(1);
    }
}

fn run() -> anyhow::Result<()> {
    // ...
    Ok(())
}
```

---

## Summary

| Tool | Role |
|---|---|
| `?` | Propagate + convert; uses `From` automatically |
| `thiserror` | Generate `Error` + `Display` + `From` for library error enums |
| `anyhow` | Type-erased error box with context chain for app code |
| `From<E>` | Bridge between error type layers; enables `?` across type boundaries |
| `Error::source()` | Walk the error chain; wired by `#[source]` / `#[from]` |
| `ApiError` enum | Map Rust errors to HTTP/gRPC status codes at the boundary |

**Next:** Module 04 covers performance profiling — Criterion benchmarks, flamegraphs, allocator profiling, and eliminating heap allocations.

## Debugging Error Handling

Errors here manifest as compile failures, lost error chains, or leaking internal details to callers.

| Symptom | Likely cause | Fix |
|---|---|---|
| "`?` operator cannot be used in a function that returns `()`" | Function not declared to return `Result` | Change return type to `Result<(), E>` or `anyhow::Result<()>` |
| "`?` can only be used in an async function that returns `Result`" | `main` or closure not returning `Result` | Change to `fn main() -> anyhow::Result<()>` or handle with `match` |
| Error chain lost; only top-level message printed | Using `format!("{e}")` instead of `format!("{e:#}")` for `anyhow` | Use `{e:#}` to print the full chain; implement `Error::source()` for custom types |
| Two `#[from]` attributes in one enum cause conflicting `From` impls | Two variants wrap the same underlying error type | Use only `#[error]` and write a manual `From` impl to disambiguate |
| Library returns `anyhow::Error`; callers cannot match variants | `anyhow` erases type information | Use `thiserror` enum in library crates; use `anyhow` only in binary/application code |
| Error messages in HTTP responses reveal internal DB query details | `AppError::Internal` variant propagates `anyhow` chain to response body | Log the anyhow chain internally; return only a generic "internal server error" message to callers |
| `unwrap()` panics in production during load | Error paths not handled during development | Replace all `unwrap()` with `?` or explicit `match`; add `#![deny(clippy::unwrap_used)]` to CI |

### Diagnose each

```bash
# Find all unwrap() calls outside of tests
grep -rn "\.unwrap()" src/ | grep -v "#\[test\]" | grep -v "//"

# Find expect() calls in production paths
grep -rn "\.expect(" src/lib.rs src/main.rs

# Verify anyhow is not used in a library crate (use thiserror there instead)
grep "anyhow" Cargo.toml src/lib.rs 2>/dev/null

# Check error chain is wired correctly by running tests with output
cargo test -- --nocapture 2>&1 | grep -E "caused by|error:"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain what the `?` operator does in two steps: the `From` conversion step and the early-return step.
2. Describe what `thiserror`'s `#[from]` attribute generates and explain how it makes `?` work across error type boundaries.
3. State the rule for when to use `thiserror` vs `anyhow` in a Rust project (library crate vs binary crate).
4. Explain `.context("msg")` in `anyhow`: what it wraps, how it builds an error chain, and how to print the full chain.
5. Design an `ApiError` enum that maps to HTTP status codes 404, 401, 422, 429, and 500, with an `Internal` variant wrapping `anyhow::Error`.
6. Walk the error chain of `Error::source()`: how `thiserror`'s `#[source]` wires it and how to traverse the full chain in code.
7. Explain why returning `anyhow::Error` from a library crate is an anti-pattern for callers that need to match on error variants.
8. State what `{e:#}` does in a format string with `anyhow::Error` and explain when you would use `{e}` instead.

➡ Next: Module 4 — Performance Profiling
