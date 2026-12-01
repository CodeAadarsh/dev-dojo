#!/usr/bin/env bash
# Setup for challenge 03-custom-error-types
set -euo pipefail

SLUG="03-custom-error-types"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
mkdir -p "$WORK/src"

cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "custom-error-types"
version = "0.1.0"
edition = "2021"

[dependencies]
thiserror = "1"
EOF

cat > "$WORK/src/lib.rs" << 'EOF'
// ── Domain: db ──────────────────────────────────────────────────────────────

pub mod db {
    // TODO: implement DbError with at least these variants:
    //   - ConnectionFailed(String) — could not connect; message describes reason
    //   - QueryFailed { query: String, reason: String } — query string and reason
    // Use #[derive(Debug, thiserror::Error)] and #[error("...")] attributes.

    #[derive(Debug)]
    pub enum DbError {
        // TODO: add variants
    }

    impl std::fmt::Display for DbError {
        fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            todo!()
        }
    }

    impl std::error::Error for DbError {}

    pub fn connect(url: &str) -> Result<(), DbError> {
        if url.is_empty() {
            return Err(DbError::ConnectionFailed("empty URL".into()));
        }
        Ok(())
    }

    pub fn query(sql: &str) -> Result<Vec<String>, DbError> {
        if sql.contains("DROP") {
            return Err(DbError::QueryFailed {
                query: sql.to_owned(),
                reason: "destructive queries not allowed".to_owned(),
            });
        }
        Ok(vec!["row1".to_owned(), "row2".to_owned()])
    }
}

// ── Domain: http_client ──────────────────────────────────────────────────────

pub mod http_client {
    // TODO: implement HttpError with at least these variants:
    //   - Timeout — request exceeded deadline
    //   - StatusError(u16) — server returned an error status code
    // Use #[derive(Debug, thiserror::Error)].

    #[derive(Debug)]
    pub enum HttpError {
        // TODO: add variants
    }

    impl std::fmt::Display for HttpError {
        fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            todo!()
        }
    }

    impl std::error::Error for HttpError {}

    pub fn get(url: &str) -> Result<String, HttpError> {
        if url.contains("timeout") {
            return Err(HttpError::Timeout);
        }
        if url.contains("500") {
            return Err(HttpError::StatusError(500));
        }
        Ok(format!("response from {url}"))
    }
}

// ── Domain: config ───────────────────────────────────────────────────────────

pub mod config {
    // TODO: implement ConfigError with at least these variants:
    //   - MissingKey(String)   — required config key not found
    //   - InvalidValue { key: String, value: String } — value failed validation
    // Use #[derive(Debug, thiserror::Error)].

    #[derive(Debug)]
    pub enum ConfigError {
        // TODO: add variants
    }

    impl std::fmt::Display for ConfigError {
        fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
            todo!()
        }
    }

    impl std::error::Error for ConfigError {}

    pub fn get_port(raw: Option<&str>) -> Result<u16, ConfigError> {
        let raw = raw.ok_or_else(|| ConfigError::MissingKey("PORT".to_owned()))?;
        raw.parse::<u16>().map_err(|_| ConfigError::InvalidValue {
            key: "PORT".to_owned(),
            value: raw.to_owned(),
        })
    }
}

// ── Unified AppError ─────────────────────────────────────────────────────────

// TODO: implement AppError that wraps all three domain errors and std::io::Error.
// Requirements:
//   - Use #[derive(Debug, thiserror::Error)]
//   - One variant per domain: Db(#[from] db::DbError), Http(#[from] http_client::HttpError),
//     Config(#[from] config::ConfigError), Io(#[from] std::io::Error)
//   - Each variant must have a #[error("...")] attribute

#[derive(Debug)]
pub enum AppError {
    // TODO: add variants
}

impl std::fmt::Display for AppError {
    fn fmt(&self, f: &mut std::fmt::Formatter<'_>) -> std::fmt::Result {
        todo!()
    }
}

impl std::error::Error for AppError {}

// ── Application function that uses ? across all boundaries ───────────────────

pub fn bootstrap(db_url: &str, api_url: &str, port_str: Option<&str>) -> Result<String, AppError> {
    db::connect(db_url)?;
    let rows = db::query("SELECT * FROM users")?;
    let _resp = http_client::get(api_url)?;
    let port = config::get_port(port_str)?;
    Ok(format!("started on port {port} with {} rows", rows.len()))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_bootstrap_success() {
        let result = bootstrap("postgres://localhost/db", "http://api.example.com", Some("8080"));
        assert!(result.is_ok(), "bootstrap failed: {:?}", result);
        let msg = result.unwrap();
        assert!(msg.contains("8080"));
        assert!(msg.contains("2 rows"));
    }

    #[test]
    fn test_db_connection_error_propagates() {
        let result = bootstrap("", "http://ok.com", Some("3000"));
        assert!(result.is_err());
        match result.unwrap_err() {
            AppError::Db(db::DbError::ConnectionFailed(_)) => {}
            other => panic!("expected AppError::Db(ConnectionFailed), got {:?}", other),
        }
    }

    #[test]
    fn test_http_timeout_propagates() {
        let result = bootstrap("postgres://localhost", "http://timeout-service.com", Some("80"));
        assert!(result.is_err());
        match result.unwrap_err() {
            AppError::Http(http_client::HttpError::Timeout) => {}
            other => panic!("expected AppError::Http(Timeout), got {:?}", other),
        }
    }

    #[test]
    fn test_config_missing_key() {
        let result = bootstrap("postgres://localhost", "http://ok.com", None);
        assert!(result.is_err());
        match result.unwrap_err() {
            AppError::Config(config::ConfigError::MissingKey(k)) => {
                assert_eq!(k, "PORT");
            }
            other => panic!("expected AppError::Config(MissingKey), got {:?}", other),
        }
    }

    #[test]
    fn test_config_invalid_port() {
        let result = bootstrap("postgres://localhost", "http://ok.com", Some("not-a-port"));
        assert!(result.is_err());
        match result.unwrap_err() {
            AppError::Config(config::ConfigError::InvalidValue { key, .. }) => {
                assert_eq!(key, "PORT");
            }
            other => panic!("expected AppError::Config(InvalidValue), got {:?}", other),
        }
    }

    #[test]
    fn test_error_display_is_non_empty() {
        let e = AppError::Config(config::ConfigError::MissingKey("X".into()));
        let msg = e.to_string();
        assert!(!msg.is_empty(), "Display impl must produce a non-empty string");
    }

    #[test]
    fn test_io_error_from() {
        let io_err = std::io::Error::new(std::io::ErrorKind::NotFound, "file missing");
        let app_err: AppError = io_err.into();
        match app_err {
            AppError::Io(_) => {}
            other => panic!("expected AppError::Io, got {:?}", other),
        }
    }
}
EOF

echo "Setup complete: $WORK"
echo "Implement the TODO sections in src/lib.rs"
echo "Run: cargo test to check your work"