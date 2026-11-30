# Solution: Lifetime Puzzle

## The Three Bugs

### Bug 1 — `get` returns `'a` not `'b`

The value `v` is a `&&'a str` dereferenced to `&'a str`. It lives for `'a` (the lifetime of the entries slice), not `'b` (the lifetime of `&self`). The fix:

```rust
pub fn get(&self, key: &str) -> Option<&'a str> {
```

This is correct because the returned slice borrows from `entries` which has lifetime `'a`, independent of how long `self` is borrowed.

### Bug 2 — `keys` should return `Vec<&'a str>`

Same issue as Bug 1. The keys come from `entries`, not from the struct itself. After the `Cache` reference (`&self`) is released, the keys are still valid because they point into the original entries slice:

```rust
pub fn keys(&self) -> Vec<&'a str> {
```

The elision in `&self` gives `self` its own unnamed lifetime `'_`. The return type should not use that unnamed lifetime — it should use the explicit `'a`.

### Bug 3 — `get_either` needs a lifetime shared by both caches

Both `a` and `b` store entries of lifetime `'a`. The returned value must have lifetime `'a` (it comes from one of the two entry slices), not `'b` or `'c` (the lifetimes of the borrows of `a` and `b`):

```rust
pub fn get_either<'b, 'c>(
    a: &'b Cache<'a>,
    b: &'c Cache<'a>,
    key: &str,
) -> Option<&'a str> {
```

## Complete Fixed `src/lib.rs`

```rust
pub struct Cache<'a> {
    entries: &'a [(&'a str, &'a str)],
}

impl<'a> Cache<'a> {
    pub fn new(entries: &'a [(&'a str, &'a str)]) -> Self {
        Cache { entries }
    }

    pub fn get(&self, key: &str) -> Option<&'a str> {
        for (k, v) in self.entries {
            if *k == key {
                return Some(v);
            }
        }
        None
    }

    pub fn keys(&self) -> Vec<&'a str> {
        self.entries.iter().map(|(k, _)| *k).collect()
    }

    pub fn get_either<'b, 'c>(
        a: &'b Cache<'a>,
        b: &'c Cache<'a>,
        key: &str,
    ) -> Option<&'a str> {
        if let Some(v) = a.get(key) {
            return Some(v);
        }
        b.get(key)
    }
}
```

## Why the Tests Require These Exact Lifetimes

- `test_keys_outlive_cache_borrow`: drops the `Cache` struct before using `keys`. If `keys` returned `Vec<&'b str>` tied to the struct borrow, the compiler would correctly reject this. The fix (`Vec<&'a str>`) tells the compiler the keys live as long as the data, not as long as the struct.
- `test_returned_ref_valid_after_cache_dropped`: same reasoning for `get`.
- `test_get_either`: passes two Cache borrows with different lifetimes (`'b ≠ 'c`). The return must be `'a` because that is the only lifetime that both returned values can share.
