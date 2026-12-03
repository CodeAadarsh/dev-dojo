# Module 05 — Unsafe Rust & FFI

## What "Unsafe" Means

`unsafe` does not disable the borrow checker. It unlocks five additional capabilities that the compiler cannot verify automatically:

1. Dereference a raw pointer (`*const T` or `*mut T`)
2. Call an `unsafe fn` or an `extern "C"` function
3. Access or mutate a `static mut` variable
4. Implement an `unsafe trait`
5. Access fields of a `union`

Everything else — lifetimes, ownership, type checking — still applies inside `unsafe`. The safety contract is shifted from "the compiler proves this safe" to "you prove this safe by invariant documentation."

The golden rule: **keep `unsafe` blocks as small as possible, and document the invariant they rely on.**

---

## 1. Raw Pointers

Raw pointers are created from references or via `std::ptr::addr_of!`:

```rust
let x = 42u64;
let p: *const u64 = &x as *const u64;
// or: let p = std::ptr::addr_of!(x);

unsafe {
    println!("{}", *p);    // dereference — only valid if p points to a live u64
}
```

Raw pointer operations:
- `ptr.add(n)` — advance by `n` elements (like C's `ptr + n`)
- `ptr.offset(n)` — signed offset
- `ptr::read(ptr)` — read without moving (copies the bytes)
- `ptr::write(ptr, val)` — write without dropping the previous value
- `ptr::copy_nonoverlapping(src, dst, count)` — `memcpy`

**Null check before dereference:**

```rust
let p: *const u64 = std::ptr::null();
assert!(!p.is_null());   // must check before dereferencing
```

---

## 2. `transmute`

`std::mem::transmute<T, U>(val)` reinterprets the bytes of `val` as type `U`. It requires `size_of::<T>() == size_of::<U>()`. It is essentially a type-level lie and should almost never be used in production.

The only legitimate uses:
- Reinterpreting a known-layout C struct from bytes
- Converting `&T` to `&[u8]` for serialization (use `bytemuck::bytes_of` instead)
- Converting between enum discriminants and their underlying integers

```rust
// Better than transmute for byte reinterpretation
use bytemuck::Pod;

#[derive(Clone, Copy, Pod, Zeroable)]
#[repr(C)]
struct Rgba { r: u8, g: u8, b: u8, a: u8 }

let pixel = Rgba { r: 255, g: 0, b: 128, a: 255 };
let bytes: &[u8] = bytemuck::bytes_of(&pixel);
```

---

## 3. FFI with C Libraries

Rust uses the C ABI (`extern "C"`) to interoperate with C code. Function declarations in `extern "C"` blocks tell the linker where to find symbols:

```rust
extern "C" {
    fn strlen(s: *const std::ffi::c_char) -> usize;
    fn malloc(size: usize) -> *mut std::ffi::c_void;
    fn free(ptr: *mut std::ffi::c_void);
}

fn safe_strlen(s: &std::ffi::CStr) -> usize {
    unsafe { strlen(s.as_ptr()) }
}
```

**`bindgen`** auto-generates FFI bindings from C headers:

```bash
cargo install bindgen-cli
bindgen libfoo/include/foo.h -o src/bindings.rs
```

**Calling Rust from C:** Mark functions `#[no_mangle]` and `extern "C"` to export them:

```rust
#[no_mangle]
pub extern "C" fn rust_add(a: u32, b: u32) -> u32 {
    a + b
}
```

---

## 4. `Pin<T>` and Self-Referential Structs

`Pin<P>` is a wrapper that prevents the value pointed to by `P` from being moved. It has two key methods:

- `Pin::new(p)` — creates `Pin<P>` from a pointer whose target type implements `Unpin` (almost all types do unless they opt out with `PhantomPinned`)
- `Pin::new_unchecked(p)` — `unsafe`; asserts you will not move the pointee

The contract: once a type is behind `Pin` and has been polled (or used in any way that might set up internal references), it must stay at its current memory address forever (or until dropped in place).

```rust
use std::pin::Pin;
use std::marker::PhantomPinned;

struct Intrusive {
    value: u64,
    self_ref: *const u64,
    _pin: PhantomPinned,
}

impl Intrusive {
    fn new_pinned(value: u64) -> Pin<Box<Self>> {
        let mut boxed = Box::pin(Intrusive {
            value,
            self_ref: std::ptr::null(),
            _pin: PhantomPinned,
        });
        // Safety: we set self_ref before returning, and the struct is pinned.
        // The Box heap address is stable; the struct will not move.
        let ptr = &boxed.value as *const u64;
        unsafe { Pin::get_unchecked_mut(Pin::as_mut(&mut boxed)).self_ref = ptr; }
        boxed
    }

    fn value_via_ptr(&self) -> u64 {
        // Safety: self_ref was set to &self.value which is valid as long as self is alive
        unsafe { *self.self_ref }
    }
}
```

---

## 5. The `Send` and `Sync` Contracts

`Send` and `Sync` are marker traits that the compiler uses to enforce thread safety:

- `T: Send` — it is safe to transfer ownership of `T` to another thread
- `T: Sync` — it is safe to share `&T` between threads (i.e., `&T: Send`)

Both are automatically derived if all fields are `Send`/`Sync`. They become `unsafe trait`s you must implement manually when you hold raw pointers or other non-safe primitives:

```rust
// A type wrapping a raw pointer that you manage carefully
struct SafePtr<T>(*mut T);

// Safety: our implementation guarantees exclusive access discipline
unsafe impl<T: Send> Send for SafePtr<T> {}
unsafe impl<T: Sync> Sync for SafePtr<T> {}
```

By implementing `Send` and `Sync`, you are asserting that your invariants prevent data races. The compiler trusts you — a wrong implementation is **undefined behavior**.

Types that are NOT `Send`:
- `Rc<T>` (non-atomic reference count)
- `Cell<T>`, `RefCell<T>` (interior mutability without locks)
- Raw pointers `*const T`, `*mut T`

---

## 6. `unsafe impl Trait`

Some traits require `unsafe` to implement because implementing them incorrectly causes UB:

- `Send`, `Sync` (as above)
- `GlobalAlloc` — the global allocator; a buggy implementation corrupts memory
- `SliceIndex` — bounds-checked indexing; must uphold the slice validity invariant
- `Pin`-aware traits in async runtimes

```rust
// GlobalAlloc example — extremely simplified
struct BumpAllocator { ... }

unsafe impl std::alloc::GlobalAlloc for BumpAllocator {
    unsafe fn alloc(&self, layout: Layout) -> *mut u8 { /* ... */ }
    unsafe fn dealloc(&self, _ptr: *mut u8, _layout: Layout) { /* bump alloc never frees */ }
}
```

---

## 7. `cargo-geiger` — Unsafe Usage Auditing

`cargo-geiger` scans your dependency tree for `unsafe` usage, letting you understand your project's total unsafe surface:

```bash
cargo install cargo-geiger
cargo geiger
```

Output shows the count of `unsafe` blocks, functions, and trait implementations per crate. Use this in security audits to identify crates whose `unsafe` usage deserves deeper review.

---

## 8. Common Unsafe Pitfalls

| Pitfall | Consequence |
|---|---|
| Double free | Frees the same memory twice; heap corruption |
| Use-after-free | Dereferences freed memory; memory corruption or crash |
| Out-of-bounds read | Reads adjacent memory; data leak or crash |
| Aliasing `*mut T` | Two `&mut` references aliased through raw pointers; UB |
| `transmute` with wrong sizes | Silent truncation or garbage reads |
| Incorrect `Send`/`Sync` impl | Data race; silently wrong output or crash |

Miri (Module 09) catches many of these at runtime. Run your unsafe code under Miri during development.

---

## Summary

| Feature | Use Case |
|---|---|
| Raw pointers | Manual memory management, FFI, ring buffers |
| `extern "C"` | Link against C libraries; expose Rust to C callers |
| `transmute` | Last resort; prefer `bytemuck` for byte reinterpretation |
| `Pin<T>` | Guarantee no move; required for self-referential async futures |
| `Send` + `Sync` | Assert thread-safety invariants the compiler cannot prove |
| `unsafe impl` | Implement contracts the compiler cannot verify |
| `cargo-geiger` | Audit dependency tree for unsafe surface |

**Next:** Module 06 covers WASM compilation — targeting `wasm32-wasi`, `wasm-pack`, and embedding WASM in Rust host processes with wasmer/wasmtime.

## Debugging Unsafe Rust & FFI

Unsafe bugs are silent at compile time and often only manifest under load, in release builds, or on specific hardware.

| Symptom | Likely cause | Fix |
|---|---|---|
| Segfault when calling a C library function | Null pointer or misaligned pointer passed across FFI | Add null check and alignment assertion before every raw pointer dereference; use `CStr` for string arguments |
| Use-after-free detected by ASan in FFI code | Rust drops a value that C still holds a pointer to | Use `Box::into_raw` to transfer ownership; call `Box::from_raw` only after C is done with the pointer |
| Miri reports "stacked borrows violation" | Two mutable raw pointers alias the same memory location | Restructure to enforce unique ownership; document the invariant in a `# Safety` comment |
| `transmute` causes wrong values when target type has padding | Struct padding not accounted for; reading garbage bytes | Use `bytemuck::Pod` with `#[repr(C)]`; never `transmute` between types with different sizes or layouts |
| Data race crash in multithreaded code with `unsafe impl Send` | Shared raw pointer accessed from multiple threads without synchronization | Add a `Mutex` or `RwLock` around the data; remove the unsound `unsafe impl Send` |
| `Pin` contract violated; pinned async future moves | Calling `mem::swap` or `mem::replace` on a `Pin<Box<T>>` | Never move out of a pinned value; use `Pin::get_unchecked_mut` only inside `unsafe` with a documented invariant |
| `bindgen`-generated bindings cause UB on a 32-bit target | C header uses `int` where layout differs from `i64` on the target | Audit with `std::mem::size_of`; use platform-independent types like `int32_t` in C headers |

### Diagnose each

```bash
# Run tests under Miri to detect UB
rustup +nightly component add miri
cargo +nightly miri test 2>&1 | grep -E "error|UB|ok|FAILED"

# Audit unsafe surface area
cargo install cargo-geiger
cargo geiger 2>/dev/null | grep -E "☢|Functions|Expressions"

# Run under AddressSanitizer (Linux only)
RUSTFLAGS="-Z sanitizer=address" cargo +nightly test \
  --target x86_64-unknown-linux-gnu 2>&1 | grep -E "ERROR|SUMMARY|PASSED"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the five capabilities that `unsafe` unlocks and explain why the borrow checker still applies inside `unsafe` blocks.
2. Describe the safety contract for dereferencing a raw pointer: what must be true about the target, alignment, and lifetime.
3. Explain what `mem::transmute` does, state one legitimate use case, and name a safer alternative for byte reinterpretation.
4. Describe `Send` and `Sync`: what each marker trait means, why they are `unsafe` to implement manually, and what goes wrong with an incorrect implementation.
5. Explain how to safely expose a Rust function to C using `#[no_mangle] extern "C"` and what ABI-level rules apply.
6. Explain the `Pin<T>` contract: what it prevents, why async futures need it, and what `PhantomPinned` signals to the compiler.
7. Describe a use-after-free scenario using raw pointers in Rust and explain how Miri detects it via the stacked borrows model.
8. Explain what `cargo-geiger` measures and state which four categories of unsafe items in a dependency you should review first during a security audit.

➡ Next: Module 6 — WASM Compilation
