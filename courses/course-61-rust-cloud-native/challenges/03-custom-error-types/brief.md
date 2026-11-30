# Challenge: Custom Error Types

## Objective

The scaffold defines three domain modules — `db`, `http_client`, and `config` — each with its own error type. Your job is to:

1. Implement the three domain error types (`DbError`, `HttpError`, `ConfigError`) with meaningful variants
2. Implement a unified `AppError` enum that wraps all three via `From<>` conversions
3. Make all tests pass — the tests use `?` to propagate errors and `match` to distinguish variants

## Rules

- Use `thiserror` for `Display` and `Error` impls (already in `Cargo.toml`)
- Each domain error type must have at least 2 variants
- `AppError` must have one variant per domain error type, plus an `Io` variant wrapping `std::io::Error`
- Do not use `anyhow` — this challenge is about structured error types
- Do not change the test file

## Setup

```bash
bash ~/.kube-dojo-work/rust-cloud-native/03-custom-error-types/setup.sh
```

## Verification

```bash
bash verify.sh
```
