# Solution: Custom Error Types

## Key Pattern: `thiserror` + `#[from]`

Replace every manual `Display`, `Error`, and `From` impl with `thiserror` derive macros.

## Complete `src/lib.rs`

```rust
pub mod db {
    #[derive(Debug, thiserror::Error)]
    pub enum DbError {
        #[error("connection failed: {0}")]
        ConnectionFailed(String),
        #[error("query failed — sql: {query}, reason: {reason}")]
        QueryFailed { query: String, reason: String },
    }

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

pub mod http_client {
    #[derive(Debug, thiserror::Error)]
    pub enum HttpError {
        #[error("request timed out")]
        Timeout,
        #[error("server returned status {0}")]
        StatusError(u16),
    }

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

pub mod config {
    #[derive(Debug, thiserror::Error)]
    pub enum ConfigError {
        #[error("missing required config key: {0}")]
        MissingKey(String),
        #[error("invalid value for key {key}: {value}")]
        InvalidValue { key: String, value: String },
    }

    pub fn get_port(raw: Option<&str>) -> Result<u16, ConfigError> {
        let raw = raw.ok_or_else(|| ConfigError::MissingKey("PORT".to_owned()))?;
        raw.parse::<u16>().map_err(|_| ConfigError::InvalidValue {
            key: "PORT".to_owned(),
            value: raw.to_owned(),
        })
    }
}

#[derive(Debug, thiserror::Error)]
pub enum AppError {
    #[error("database error: {0}")]
    Db(#[from] db::DbError),
    #[error("http error: {0}")]
    Http(#[from] http_client::HttpError),
    #[error("config error: {0}")]
    Config(#[from] config::ConfigError),
    #[error("I/O error: {0}")]
    Io(#[from] std::io::Error),
}

pub fn bootstrap(db_url: &str, api_url: &str, port_str: Option<&str>) -> Result<String, AppError> {
    db::connect(db_url)?;
    let rows = db::query("SELECT * FROM users")?;
    let _resp = http_client::get(api_url)?;
    let port = config::get_port(port_str)?;
    Ok(format!("started on port {port} with {} rows", rows.len()))
}
```

## Why `#[from]` Works

`thiserror`'s `#[from]` attribute generates `impl From<SourceType> for AppError` for each annotated variant. The `?` operator automatically calls `From::from(e)` on the error before returning it. So `db::connect(url)?` in a function returning `Result<_, AppError>` works because `From<DbError> for AppError` is now implemented.
