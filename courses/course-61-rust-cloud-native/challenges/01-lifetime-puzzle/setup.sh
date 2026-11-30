#!/usr/bin/env bash
# Setup for challenge 01-lifetime-puzzle
# Creates a Rust project with broken lifetime annotations.
# Idempotent — safe to re-run.
set -euo pipefail

SLUG="01-lifetime-puzzle"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
mkdir -p "$WORK/src"

cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "lifetime-puzzle"
version = "0.1.0"
edition = "2021"
EOF

# This file has THREE broken lifetime annotations.
# The learner must fix them without changing semantics.
cat > "$WORK/src/lib.rs" << 'EOF'
// A simple in-memory cache that borrows its entries from an external slice.
// Three lifetime annotations below are wrong — fix them.

pub struct Cache<'a> {
    entries: &'a [(&'a str, &'a str)],
}

impl<'a> Cache<'a> {
    pub fn new(entries: &'a [(&'a str, &'a str)]) -> Self {
        Cache { entries }
    }

    // BUG 1: This method should return a string slice that lives as long as
    // the entries slice ('a), but the annotation incorrectly ties the return
    // lifetime to self instead.  Fix the return lifetime.
    pub fn get<'b>(&'b self, key: &str) -> Option<&'b str> {
        for (k, v) in self.entries {
            if *k == key {
                return Some(v);
            }
        }
        None
    }

    // BUG 2: This method returns a Vec of keys.  The keys borrow from 'a,
    // but the return type claims they live for 'b (the borrow of self).
    // Fix the return lifetime so callers can hold the Vec after &self is gone.
    pub fn keys<'b>(&'b self) -> Vec<&'b str> {
        self.entries.iter().map(|(k, _)| *k).collect()
    }

    // BUG 3: This method takes two Cache references and returns the value
    // from whichever cache contains the key.  The return lifetime is wrong —
    // it needs to reflect that the returned slice could come from either cache.
    pub fn get_either<'b, 'c>(
        a: &'b Cache<'a>,
        b: &'c Cache<'a>,
        key: &str,
    ) -> Option<&'b str> {
        if let Some(v) = a.get(key) {
            return Some(v);
        }
        b.get(key)
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_basic_get() {
        let data = [("name", "alice"), ("role", "engineer")];
        let cache = Cache::new(&data);
        assert_eq!(cache.get("name"), Some("alice"));
        assert_eq!(cache.get("missing"), None);
    }

    #[test]
    fn test_keys_outlive_cache_borrow() {
        let data = [("x", "1"), ("y", "2"), ("z", "3")];
        let keys: Vec<&str> = {
            let cache = Cache::new(&data);
            cache.keys()
            // `cache` borrow of Cache struct ends here, but keys should still be valid
            // because they borrow from `data`, not from the Cache struct itself.
        };
        // If lifetimes are correct, keys is still usable here.
        assert!(keys.contains(&"x"));
        assert!(keys.contains(&"y"));
    }

    #[test]
    fn test_get_either() {
        let data_a = [("host", "localhost")];
        let data_b = [("port", "8080")];
        let cache_a = Cache::new(&data_a);
        let cache_b = Cache::new(&data_b);

        let host = Cache::get_either(&cache_a, &cache_b, "host");
        let port = Cache::get_either(&cache_a, &cache_b, "port");
        assert_eq!(host, Some("localhost"));
        assert_eq!(port, Some("8080"));
    }

    #[test]
    fn test_returned_ref_valid_after_cache_dropped() {
        let data = [("key", "value")];
        let result: Option<&str> = {
            let cache = Cache::new(&data);
            cache.get("key")
            // cache is dropped here; result must still be valid if lifetimes are correct
        };
        assert_eq!(result, Some("value"));
    }
}
EOF

echo "Setup complete: $WORK"
echo "The project does NOT compile yet — fix the lifetime annotations in src/lib.rs"
echo "Run: cargo build 2>&1 to see the errors"