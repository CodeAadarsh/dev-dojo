# Module 01 — Ownership & Borrowing Deep Dive

## Why This Module Matters

Rust's ownership model is not syntactic sugar over garbage collection. It is a compile-time proof system. Every `clone()` you add to silence the borrow checker is a signal that you have not yet internalized ownership — you are negotiating with the compiler instead of thinking with it.

This module builds the mental model that makes Rust code flow naturally, covering move semantics at the ABI level, the full borrow-checker algorithm, lifetime elision rules, NLL, and the hard problem of self-referential structs.

---

## 1. Move Semantics Under the Hood

In Rust, every value has a single owner. When you assign a value to a new binding or pass it to a function, ownership *moves* — the original binding becomes invalid and the compiler rejects any further use of it.

```rust
let s1 = String::from("hello");
let s2 = s1;          // s1 is moved; its stack slot is logically erased
// println!("{}", s1); // error: use of moved value
```

What actually happens at the machine level depends on the size and `Copy` status of the type:

- **`Copy` types** (integers, booleans, `&T` references, `[T; N]` where `T: Copy`): the value is bitwise-copied to the new location; the original remains valid.
- **Non-`Copy` types** (heap-owning types like `String`, `Vec<T>`, `Box<T>`): the stack representation (ptr + len + cap for `String`) is bitwise-copied to the new location, the original binding is invalidated by the compiler, and the destructor runs only once at the new owner's scope end.

There is no runtime cost to a move. The "invalidation" is purely a compile-time concept enforced by the borrow checker — LLVM sees a plain register or stack-slot copy.

### Moves Into Functions and Return Values

```rust
fn take(s: String) -> usize { s.len() }

let name = String::from("world");
let n = take(name);   // name is moved into take; dropped when take returns
// name is gone here — accessing it is a compile error
```

NRVO (Named Return Value Optimization): the compiler often elides the copy of a returned value and constructs it directly into the caller's storage. Rust guarantees this is semantics-preserving because `Drop` only runs once.

---

## 2. The Borrow Checker Algorithm

The borrow checker enforces two invariants simultaneously:

1. At any point, there is **either** one mutable reference **or** any number of immutable references — never both.
2. All references must be valid for their entire lifetime (no dangling pointers).

The algorithm works on a region-based model. Every borrow `&'a T` is associated with a lifetime region `'a`, which is a set of program points. The region must:
- Start no earlier than the creation of the borrow.
- End no later than the last use of the borrow.
- Not outlive the value being borrowed.

Modern Rust uses **Non-Lexical Lifetimes (NLL)**, introduced in Rust 2018 and stabilized in Rust 2021. Before NLL, regions were tied to lexical scopes (the `{...}` block). With NLL, the region shrinks to the actual last use, eliminating many false positives:

```rust
let mut v = vec![1, 2, 3];
let first = &v[0];         // immutable borrow starts here
println!("{}", first);     // last use of `first` — borrow ends HERE (NLL)
v.push(4);                 // OK: immutable borrow is gone
```

Before NLL, this would have failed because the immutable borrow of `v` extended lexically to the end of the block, conflicting with the mutable borrow needed by `push`.

---

## 3. Lifetime Annotations — Explicit Parameterization

When a function takes multiple references and returns one, the compiler needs to know which input lifetime the output borrows from. Without annotation it cannot prove safety:

```rust
// Which input does the return borrow from? The compiler cannot guess.
fn longest<'a>(x: &'a str, y: &'a str) -> &'a str {
    if x.len() > y.len() { x } else { y }
}
```

`'a` here means: "the returned reference lives at most as long as the shorter of `x` and `y`." The annotation is a constraint on the caller, not an instruction to the runtime.

### Struct Lifetimes

A struct that holds a reference must be parameterized by a lifetime. It cannot outlive the data it references:

```rust
struct Important<'a> {
    part: &'a str,
}

impl<'a> Important<'a> {
    fn level(&self) -> &str {   // elided: returns a borrow of self, not 'a
        "high"
    }
    fn announce(&self) -> &'a str {  // explicit: returns a borrow into 'a
        self.part
    }
}
```

---

## 4. Lifetime Elision Rules

The compiler silently applies three elision rules, eliminating most annotations in practice:

**Rule 1:** Each elided lifetime parameter in input position gets its own distinct lifetime.

```rust
fn first_word(s: &str) -> &str // desugars to:
fn first_word<'a>(s: &'a str) -> &'a str
```

Wait — that applied Rule 1 AND Rule 3. Let's be precise:

**Rule 1 — input lifetime parameters:** `fn foo(x: &T, y: &U)` becomes `fn foo<'a, 'b>(x: &'a T, y: &'b U)`.

**Rule 2 — single input reference:** If exactly one input lifetime is introduced, it is used for all elided output lifetimes.

**Rule 3 — method receiver:** If one of the inputs is `&self` or `&mut self`, its lifetime is used for all elided output lifetimes.

```rust
// Rule 2 applies: one input lifetime → used for output
fn trim(s: &str) -> &str { s.trim() }

// Rule 3 applies: &self receiver → used for output
impl Cache {
    fn get(&self, key: &str) -> Option<&Value> { ... }
    //          ^this key's lifetime does NOT bleed into the return
    //           because Rule 3 picks &self's lifetime for the output
}
```

Understanding these rules lets you read unfamiliar lifetimes fluently and annotate only where elision cannot apply.

---

## 5. Non-Lexical Lifetimes (NLL) In Depth

NLL models the lifetime of a borrow as the **liveness** of the reference variable — a standard dataflow concept. The region of a borrow `r: &'a T` is the set of program points where `r` is live (i.e., might be used in a future execution path).

This matters for control flow:

```rust
let mut map = HashMap::new();
map.insert("a", 1);

if let Some(v) = map.get("a") {    // immutable borrow starts
    println!("{v}");               // last use if this branch is taken
}                                  // borrow ends here — before the else

map.insert("b", 2);                // OK: borrow is dead in all paths here
```

NLL also enables the **two-phase borrow** optimization, allowing the following:

```rust
let mut v = vec![1, 2, 3];
v.push(v.len());  // OK in Rust 2021 with NLL: v.len() is a "reservation"
                  // borrow; the actual mutable borrow begins at the call site
```

---

## 6. Self-Referential Structs

This is the hardest ownership problem in Rust. A struct that holds both data and a reference into that data cannot move safely, because moving the data invalidates the reference:

```rust
// This does NOT compile
struct SelfRef {
    data: String,
    ptr: &str,  // wants to point into data — but which lifetime?
}
```

The standard solutions:

### a) Index Instead of Reference

Store an index or offset into `data` rather than a reference. This is always safe and avoids lifetime complexity.

### b) `Pin<Box<T>>` with `unsafe`

`Pin<P>` guarantees that the pointee will not be moved. Combined with `unsafe`, you can store a raw pointer into heap-allocated data:

```rust
use std::pin::Pin;
use std::marker::PhantomPinned;

struct SelfRef {
    data: String,
    ptr: *const u8,       // raw pointer — unsafe to dereference
    _pin: PhantomPinned,  // opts out of Unpin
}

impl SelfRef {
    fn new(data: String) -> Pin<Box<Self>> {
        let mut boxed = Box::pin(SelfRef {
            data,
            ptr: std::ptr::null(),
            _pin: PhantomPinned,
        });
        // Safe: we have exclusive access and the struct is pinned
        let ptr = boxed.data.as_ptr();
        unsafe {
            let mut_ref = Pin::as_mut(&mut boxed);
            Pin::get_unchecked_mut(mut_ref).ptr = ptr;
        }
        boxed
    }
}
```

### c) The `ouroboros` or `self_cell` Crates

These crates provide safe macros for self-referential structs, generated via procedural macros. Use them in production when `Pin + unsafe` feels too fragile.

---

## 7. The `Sized` Trait and DSTs

Most types in Rust are `Sized` — their size is known at compile time. Dynamically Sized Types (DSTs) like `str` and `[T]` are not `Sized` and can only be used behind a pointer.

When you write `fn foo<T>(x: T)`, `T` is implicitly bounded by `T: Sized`. To accept unsized types you must opt out: `fn foo<T: ?Sized>(x: &T)`.

Trait objects (`dyn Trait`) are DSTs. `Box<dyn Error>` stores the data behind a fat pointer that carries both the data address and a vtable pointer.

---

## 8. Variance, Covariance, and Contravariance

Variance describes how subtype relationships propagate through generic types:

- `&'a T` is **covariant** in `'a` — a longer-lived reference can be used where a shorter-lived one is expected.
- `&'a mut T` is **invariant** in `T` — you cannot substitute a `&mut String` where a `&mut str` is expected even though `String: Deref<Target=str>`.
- `fn(T) -> U` is **contravariant** in `T` and covariant in `U` — a function accepting a wider input type can substitute for one expecting a narrower input.

These rules are enforced automatically for standard library types. When you write custom types with `PhantomData`, you must annotate variance explicitly:

```rust
// Covariant in 'a and T (like &'a T):
struct MyRef<'a, T> {
    _phantom: PhantomData<&'a T>,
}

// Invariant in T (like &'a mut T):
struct MyMutRef<'a, T> {
    _phantom: PhantomData<&'a mut T>,
}
```

---

## Summary

| Concept | Key Insight |
|---|---|
| Move semantics | Bitwise copy + compile-time invalidation; zero runtime cost |
| Borrow checker | Region-based liveness analysis; proven safe at compile time |
| NLL | Regions shrink to actual last use; eliminates lexical false positives |
| Lifetime elision | Three rules cover ~90% of cases; annotate only ambiguous multi-ref fns |
| Self-referential structs | Requires `Pin` + raw pointers or index-based indirection |
| Variance | Covariant `&T`, invariant `&mut T`; critical when building generic containers |

**Next:** Module 02 covers async Rust and the Tokio runtime — where ownership meets concurrent execution.

## Debugging Ownership & Borrowing

Borrow checker errors feel cryptic until you map them to the underlying lifetime region violation.

| Symptom | Likely cause | Fix |
|---|---|---|
| "cannot borrow `x` as mutable because it is also borrowed as immutable" | Mutable and immutable borrow active at the same program point | Drop the immutable borrow before the mutable one; NLL narrows regions but cannot help if there is a real use |
| "use of moved value: `name`" after a function call | Non-`Copy` value was moved into a function; original binding invalid | Pass `&name` to borrow; call `.clone()` only when independent ownership is genuinely needed |
| "lifetime may not live long enough" in a struct holding a reference | Struct lifetime parameter not tied to the reference field | Add `'a` to the struct and `impl` block; ensure the field's lifetime is bounded by the struct's lifetime parameter |
| "returns a reference to data owned by the current function" | Returning a reference to a local variable that will be dropped | Return the owned value instead, or use `'static` only if the data truly lives forever |
| Deadlock calling `borrow_mut()` on a `RefCell` | Two simultaneous `borrow_mut()` guards active on the same `RefCell` | Drop the first `RefMut` guard before calling `borrow_mut()` again |
| Compile error: "types differ in mutability" with `PhantomData` | Variance annotation incorrect for the type parameter | Use `PhantomData<&'a mut T>` for invariance; `PhantomData<&'a T>` for covariance |
| Self-referential struct panics or corrupts data on move | Raw pointer into self without `Pin`; move invalidates the pointer | Wrap in `Pin<Box<Self>>`; add `PhantomPinned`; or use the `self_cell` crate |

### Diagnose each

```bash
# Get compiler explanation for borrow check errors
rustc --explain E0502   # immutable + mutable borrow conflict
rustc --explain E0505   # use of moved value
rustc --explain E0106   # missing lifetime specifier

# See expanded lifetimes after desugaring
cargo check 2>&1 | grep -A5 "note:"

# Test self-referential struct safety under Pin
cargo +nightly miri test 2>&1 | grep -E "error|UB|ok"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain what happens at the machine level when a `String` is moved from one binding to another and state the runtime cost.
2. State the two invariants the borrow checker enforces simultaneously and give a minimal code example that violates each.
3. Describe what NLL changed about lifetime regions and show a code example that compiles with NLL but not with lexical lifetimes.
4. Apply the three lifetime elision rules to annotate `fn get(cache: &Cache, key: &str) -> Option<&Value>` with explicit lifetimes.
5. Explain the problem with self-referential structs, state why the compiler rejects them, and name two production-safe solutions.
6. Distinguish `Copy` types from non-`Copy` types at the ABI level and give two examples of each from the standard library.
7. Explain covariance and invariance: state whether `&'a T` is covariant or invariant in `'a` and what practical consequence this has for subtypes.
8. Given a struct `Wrapper<T>` with a field `PhantomData<*mut T>`, state what variance the struct has and name the safety implication.

➡ Next: Module 2 — Async Rust & Tokio
