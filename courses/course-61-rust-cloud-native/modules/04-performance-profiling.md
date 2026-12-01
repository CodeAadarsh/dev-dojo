# Module 04 — Performance Profiling

## The Profiling Loop

Optimize what you measure. The loop:

1. **Hypothesis** — form a specific guess about where cycles or allocations go
2. **Measure** — run the benchmark or profiler to confirm/refute
3. **Change** — make one targeted change
4. **Verify** — re-measure; confirm improvement

Skip any step and you are optimizing by intuition, which is usually wrong.

---

## 1. Criterion Benchmarks

Criterion is the standard Rust micro-benchmark framework. It runs your function many times, applies statistical analysis, and reports throughput, latency, and regression detection.

**Setup:**

```toml
[dev-dependencies]
criterion = { version = "0.5", features = ["html_reports"] }

[[bench]]
name = "my_bench"
harness = false
```

**A complete benchmark:**

```rust
// benches/my_bench.rs
use criterion::{black_box, criterion_group, criterion_main, BenchmarkId, Criterion};

fn sum_naive(v: &[u64]) -> u64 {
    v.iter().sum()
}

fn sum_simd(v: &[u64]) -> u64 {
    v.chunks(4).map(|c| c.iter().sum::<u64>()).sum()
}

fn bench_sum(c: &mut Criterion) {
    let mut group = c.benchmark_group("sum");
    for size in [100usize, 10_000, 1_000_000] {
        let data: Vec<u64> = (0..size as u64).collect();
        group.bench_with_input(BenchmarkId::new("naive", size), &data, |b, d| {
            b.iter(|| sum_naive(black_box(d)))
        });
        group.bench_with_input(BenchmarkId::new("simd", size), &data, |b, d| {
            b.iter(|| sum_simd(black_box(d)))
        });
    }
    group.finish();
}

criterion_group!(benches, bench_sum);
criterion_main!(benches);
```

`black_box` prevents the optimizer from eliminating the computation entirely.

Run with: `cargo bench`

Criterion writes HTML reports to `target/criterion/`. The report shows time distributions, outlier detection, and comparison to previous runs. Run with `--save-baseline name` to persist a baseline for regression detection.

---

## 2. Flamegraphs

A flamegraph visualizes where CPU time is spent. Each rectangle is a function; its width is proportional to its share of CPU time. The y-axis is call depth.

**Using `cargo-flamegraph`:**

```bash
cargo install flamegraph
# macOS requires: sudo cargo flamegraph --bin my_binary
cargo flamegraph --bench my_bench -- --bench
```

The output is `flamegraph.svg` — open in a browser and click to zoom into hot paths.

**On Linux with `perf`:**

```bash
cargo build --release
perf record -g --call-graph=dwarf ./target/release/my_binary
perf script | stackcollapse-perf.pl | flamegraph.pl > flamegraph.svg
```

The `--call-graph=dwarf` flag captures full stack unwinds. Without it, perf loses stack frames at inlining boundaries.

**Reading a flamegraph:**
- Wide base rectangles = hot functions; fix these first
- Towers of thin rectangles = deep call chains, often not the bottleneck
- Jagged tops = many different callee paths from one function; heterogeneous work

---

## 3. `perf` for Hardware Counters

`perf stat` reports hardware counter events — instructions, cache misses, branch mispredictions:

```bash
perf stat -e cache-misses,cache-references,instructions,cycles ./my_binary
```

Key ratios:
- **IPC (instructions per cycle):** modern CPUs target ~4. Under 1 = heavily memory-bound.
- **Cache miss rate:** `cache-misses / cache-references`. Over 10% = data layout problem.
- **Branch misprediction rate:** `branch-misses / branches`. Over 1% = unpredictable branches.

For cache-bound code, reorganize data structures for sequential access (struct-of-arrays instead of array-of-structs).

---

## 4. Allocator Profiling

Heap allocation is frequently the bottleneck in Rust code that is otherwise algorithmically correct. Options:

### `cargo-heaptrack`

Traces every `malloc`/`free` call and reports total allocations, peak RSS, and hot allocation sites:

```bash
cargo install cargo-heaptrack
cargo heaptrack --bin my_binary
# Opens heaptrack-gui or generates a report
```

### `dhat` (DHAT profiler via Valgrind)

Detailed heap analysis — tracks live bytes, total bytes, number of allocations per site:

```bash
valgrind --tool=dhat ./my_binary
```

### Global Allocator Override

Swap `jemalloc` or `mimalloc` for the system allocator to reduce fragmentation in long-running services:

```toml
[dependencies]
tikv-jemallocator = "0.5"
```

```rust
#[global_allocator]
static ALLOC: tikv_jemallocator::Jemalloc = tikv_jemallocator::Jemalloc;
```

jemalloc typically improves throughput by 10–30% in allocation-heavy workloads by reducing lock contention on the free list.

---

## 5. Avoiding Heap Allocations

### Stack allocation instead of `Box`

```rust
// Allocates on heap
let x: Box<[u8; 4096]> = Box::new([0u8; 4096]);

// Stack allocation — zero cost, no allocator call
let x: [u8; 4096] = [0u8; 4096];
```

### `SmallVec` for small collections

```rust
use smallvec::SmallVec;

// Stores up to 4 elements on the stack; spills to heap only when larger
let mut v: SmallVec<[u8; 4]> = SmallVec::new();
```

### `Cow<'_, str>` for conditional cloning

```rust
use std::borrow::Cow;

fn maybe_uppercase(s: &str) -> Cow<'_, str> {
    if s.chars().all(|c| c.is_uppercase()) {
        Cow::Borrowed(s)    // zero allocation
    } else {
        Cow::Owned(s.to_uppercase())   // allocates only when needed
    }
}
```

### String interning

Repeated allocation of the same strings (config keys, metric labels) wastes both memory and allocator time. Use `Arc<str>` or the `internment` crate to intern strings — equal strings share one heap allocation:

```rust
use std::sync::Arc;

let a: Arc<str> = Arc::from("http.request.duration");
let b = a.clone();   // reference count increment; no allocation
```

---

## 6. Compile-Time Profiling

Large Rust projects have slow compile times. Useful tools:

```bash
# Show per-crate compile times
cargo build --timings

# Find the most expensive monomorphizations
cargo build -Z time-passes 2>&1 | grep "^time:" | sort -k2 -rn | head -20
```

Strategies to improve:
- Reduce monomorphization: use `dyn Trait` instead of `impl Trait` in internal code where the vtable cost is acceptable
- Split large crates into smaller ones — incremental compilation operates at crate granularity
- Use `cargo-chef` in Docker builds to cache the dependency compilation layer

---

## 7. Release Profile Tuning

The default release profile is a starting point, not the end state:

```toml
[profile.release]
opt-level = 3           # maximum optimization
lto = "thin"            # link-time optimization across crate boundaries
codegen-units = 1       # single codegen unit for best inlining
strip = "symbols"       # strip debug symbols from binary
panic = "abort"         # remove panic unwinding machinery
```

`lto = "fat"` is slower to compile but can produce smaller, faster binaries by inlining across more boundaries. Use `thin` in CI, `fat` for release artifacts.

---

## Summary

| Tool | What It Measures |
|---|---|
| `criterion` | Latency and throughput of small functions; regression detection |
| `flamegraph` | CPU time distribution across call graph |
| `perf stat` | Hardware counters: IPC, cache misses, branch mispredictions |
| `heaptrack` / `dhat` | Heap allocation sites, peak RSS, allocation count |
| `cargo --timings` | Per-crate compile time analysis |
| `jemalloc` | Allocator replacement to reduce fragmentation and lock contention |

**Next:** Module 05 covers unsafe Rust and FFI — raw pointers, C interop, `transmute`, and the `Send`+`Sync` contract.
