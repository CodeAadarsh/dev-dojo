# Module 09 — Memory Safety Audit

## Why This Module Exists

Rust's ownership system prevents the memory safety bugs that dominate C/C++ CVE databases. But `unsafe` blocks opt out of those guarantees, FFI brings in C's rules, and third-party crates may have subtle undefined behavior. This module teaches you to audit code — yours and your dependencies' — using the same tools used by the Rust security team and major production projects.

---

## 1. Memory Safety Bugs in C/C++ (the Problem Being Solved)

The most exploited memory safety bugs in C/C++:

| Bug | Description | Rust Status |
|---|---|---|
| Use-after-free | Dereference a pointer to deallocated memory | Impossible in safe Rust (ownership) |
| Buffer overflow | Write past the end of an array | Impossible without `unsafe` (bounds checks) |
| Double-free | Free the same allocation twice | Impossible (ownership; `drop` runs once) |
| Null dereference | Dereference a null pointer | Impossible in safe Rust (`Option<T>` for nullability) |
| Data race | Concurrent reads and writes without synchronization | Impossible in safe Rust (`Send`/`Sync` contracts) |
| Stack overflow via unbounded recursion | Exhausts stack space | Possible but detectable; Rust provides no guarantee |
| Dangling pointer from iterator invalidation | Iterator borrows while container mutates | Impossible in safe Rust (borrow checker) |

The qualifier "in safe Rust" is load-bearing. The same guarantees do not hold inside `unsafe` blocks.

---

## 2. Miri — The Meta-Interpreter

Miri is an interpreter for Rust's MIR (Mid-level IR) that tracks pointer provenance, alignment, initialization, and borrow validity with mathematical precision. It detects:

- Use-after-free
- Stacked-borrows violations (alias analysis violations)
- Uninitialized memory reads
- Incorrect `NonNull` / `NonZero` assumptions
- Incorrect use of `std::mem::uninitialized` / `MaybeUninit`
- Invalid enum discriminants
- Reading across allocation boundaries

### Running Miri

```bash
# Install Miri
rustup +nightly component add miri

# Run your tests under Miri
cargo +nightly miri test

# Run a specific test
cargo +nightly miri test test_name

# Miri on a binary
cargo +nightly miri run
```

Miri is 100–1000x slower than native execution. Use it in CI on every test involving `unsafe` code, not on the full test suite.

### Example: Stacked Borrows Violation

```rust
unsafe fn bad_aliasing() {
    let mut x: i32 = 42;
    let r1: *mut i32 = &mut x;
    let r2: *mut i32 = r1;      // create second raw mut pointer
    *r1 = 10;
    *r2 = 20;   // Miri: "creating a mutable reference from a raw pointer
                //  invalidates other accesses through the same location"
}
```

Miri's stacked-borrows model enforces an ordering: each borrow must be "popped" off the stack before the one below it is used. Violating this is undefined behavior — C compilers exploit it for optimization, producing incorrect binaries.

---

## 3. Setting Up a Miri Test Harness

For a crate with unsafe code, add dedicated Miri tests:

```rust
// src/lib.rs

#[cfg(test)]
mod miri_tests {
    use super::*;

    #[test]
    fn test_ring_buffer_no_ub() {
        let mut rb = RingBuffer::new(8);
        for i in 0u32..8 {
            assert!(rb.push(i));
        }
        for i in 0u32..8 {
            assert_eq!(rb.pop(), Some(i));
        }
    }

    #[test]
    fn test_no_use_after_free() {
        let buf = vec![1u8, 2, 3];
        let ptr = buf.as_ptr();
        drop(buf);
        // This line must NOT appear in production code.
        // Under Miri, any attempt to read *ptr here would be caught.
        // We only verify that the safe code path is clean.
        let _ok = vec![4u8, 5, 6];  // allocator reuse in safe code is fine
    }
}
```

Run these explicitly in CI:

```yaml
# .github/workflows/miri.yml
- name: Run Miri
  run: cargo +nightly miri test miri_tests::
```

---

## 4. `cargo-geiger` — Unsafe Surface Audit

`cargo-geiger` counts unsafe items in your crate and all transitive dependencies:

```bash
cargo install cargo-geiger
cargo geiger
```

Output format:

```
Metric output format: x/y
    x = unsafe code used by the build
    y = total unsafe code found in the crate

Symbols: 
    🔒  No unsafe usage found, declares #![forbid(unsafe_code)]
    ❓  No unsafe usage found, missing #![forbid(unsafe_code)]
    ☢️  Unsafe usage found

Functions  Expressions  Impls  Traits  Methods  Dependency
0/0        0/0          0/0    0/0     0/0      🔒  my_crate 0.1.0
3/3        17/42        1/1    0/0     0/0      ☢️  some-unsafe-dep 1.2.3
```

For a security audit, review every crate with `☢️`. Focus on:
- Raw pointer arithmetic
- FFI bindings (untrusted C code)
- `mem::transmute` usage
- Manual `Send`/`Sync` implementations

---

## 5. `#![forbid(unsafe_code)]`

Add this attribute to your crate root to make the compiler reject any `unsafe` block at compile time:

```rust
#![forbid(unsafe_code)]
```

This is the strongest possible safety guarantee for a crate. Use it in all crates that do not need `unsafe`. When a dependency requires `unsafe`, use the `unsafe_code` lint to restrict where it appears:

```rust
#![warn(unsafe_code)]   // Warn but do not error (for crates that need some unsafe)
```

---

## 6. AddressSanitizer (ASan)

ASan instruments memory accesses at runtime to catch buffer overflows, use-after-free, and other memory errors in code that includes `unsafe` blocks. It has lower overhead than Miri but is not exhaustive:

```bash
RUSTFLAGS="-Z sanitizer=address" cargo +nightly test --target x86_64-unknown-linux-gnu
```

ASan requires Linux (or macOS with limited support). Use it in CI alongside Miri for defense-in-depth.

---

## 7. Identifying Use-After-Free Patterns in Rust Equivalents

Understanding what use-after-free looks like in Rust unsafe code helps when reviewing third-party crates:

```rust
// WRONG: returning a reference to a local that is about to be dropped
unsafe fn dangling_ref() -> &'static str {
    let s = String::from("hello");
    // Safety: UNSOUND — s is dropped at end of function; the reference dangles
    std::mem::transmute::<&str, &'static str>(s.as_str())
}

// WRONG: manual free + continued use
unsafe fn use_after_free() {
    let mut v = Vec::<u32>::with_capacity(4);
    v.push(1);
    let raw = v.as_mut_ptr();
    std::mem::drop(v);          // Vec is freed here
    *raw = 99;                  // UB: writing to freed memory
}

// WRONG: iterator invalidation via raw pointer
unsafe fn iterator_invalidation() {
    let mut v = vec![1u32, 2, 3];
    let p = v.as_ptr();
    v.push(4);                  // may reallocate the backing store
    println!("{}", *p);         // p might now point to freed memory
}
```

Miri catches all three patterns. The correct Rust code uses references (`&`/`&mut`) which the borrow checker tracks — the above patterns require `unsafe` to even express, making them auditable.

---

## 8. The Rustonomicon

The Rustonomicon (`https://doc.rust-lang.org/nomicon/`) is the official guide to unsafe Rust. Required reading before writing any `unsafe` code in production:

- Chapter 1: Meet safe and unsafe
- Chapter 3: Ownership and lifetimes
- Chapter 8: Implementing Vec from scratch (complete unsafe example)
- Chapter 9: Implementing Arc
- Chapter 11: FFI

---

## Summary

| Tool | Coverage | Speed |
|---|---|---|
| Miri | Stacked borrows, UB, uninitialized reads | 100–1000x slower |
| ASan | Buffer overflows, use-after-free, heap corruption | 2–5x slower |
| `cargo-geiger` | Static count of unsafe items per crate | Near-instant |
| `#![forbid(unsafe_code)]` | Compile-time prohibition of unsafe | Zero cost |
| Borrow checker | Use-after-free, data races, dangling refs (safe code only) | Zero cost |

**You have completed the Rust for Cloud-Native Engineering course.** The 8 challenges ahead test everything from lifetime puzzle-solving to building a kube-rs operator. Each ships a failing Cargo project — make the tests pass.

## Debugging Memory Safety Audits

Memory safety failures surface silently — the program compiles, appears to work in tests, but corrupts memory or crashes in production under optimizer or platform changes.

| Symptom | Likely cause | Fix |
|---|---|---|
| Miri reports "use of uninitialized memory" | `MaybeUninit<T>` written partially; `assume_init()` called too early | Write all fields before calling `assume_init()`; use `MaybeUninit::zeroed()` for zero-initialization |
| Miri reports "stacked borrows violation" | Two mutable raw pointers alias the same memory location | Restructure for unique ownership; use `UnsafeCell` for interior mutability with raw pointers |
| ASan reports "heap-use-after-free" in a release build that passes debug tests | Compiler optimized away the use in debug mode; UB exposed by optimizer | Run all tests under ASan in debug mode too; fix the underlying ownership invariant |
| `cargo-geiger` shows 0/0 unsafe but crate behaves unsafely | Unsafe is in a dependency, not the crate itself | Run `cargo geiger --all-deps`; audit every `☢️` crate in the report |
| `#![forbid(unsafe_code)]` causes compile error in a crate that needs raw I/O | Direct `unsafe` needed for a specific system call or FFI | Move the unsafe code to a small dedicated sub-crate without `forbid`; keep the main crate clean |
| Miri is too slow; CI times out on a large test suite | Miri runs all tests at 100–1000× slowdown | Run only tests in a `miri_tests::` module; exclude IO-heavy integration tests with `#[cfg(not(miri))]` |
| `transmute` from a C struct produces garbage values | Struct padding differences between Rust and C layouts | Add `#[repr(C)]` to the Rust struct; use `bindgen` to generate correct layout; validate with `std::mem::size_of` |

### Diagnose each

```bash
# Run only unsafe-focused tests under Miri
cargo +nightly miri test miri_tests 2>&1 | grep -E "error|UB|ok|FAILED"

# Full unsafe surface report including transitive dependencies
cargo install cargo-geiger
cargo geiger --all-deps 2>/dev/null | grep -E "☢|Functions|Expressions"

# AddressSanitizer on Linux
RUSTFLAGS="-Z sanitizer=address" cargo +nightly test \
  --target x86_64-unknown-linux-gnu 2>&1 | grep -E "ERROR|SUMMARY|PASSED"

# Check struct layout and padding
cargo +nightly rustc -- -Z print-type-sizes 2>&1 | grep -E "size|align|padding"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. List the seven most common memory safety bugs in C/C++ from this module and state which are impossible in safe Rust and why.
2. Explain what Miri is, what IR it interprets, and what the stacked borrows model enforces for raw pointer aliasing.
3. Describe three categories of UB that Miri detects that the Rust compiler alone does not catch at compile time.
4. Explain the difference between Miri and ASan: what each catches, their performance overhead, and when to use each in CI.
5. Explain what `cargo-geiger` measures and state four categories of unsafe items in dependencies that warrant manual code review.
6. Describe the safety invariant for `MaybeUninit<T>`: when it is safe to call `assume_init()` and what happens if you call it too early.
7. Explain `#![forbid(unsafe_code)]`: what it does, in which crates you should use it, and how to handle the case where a dependency requires unsafe.
8. Walk through the use-after-free example from this module involving a `Vec` raw pointer and explain precisely which line introduces UB and why Miri flags it.

➡ Next: Module 9 Challenges — Memory Safety Practice
