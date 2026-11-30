# Solution: Criterion Benchmark

## Complete `benches/sorting_bench.rs`

```rust
use criterion::{black_box, criterion_group, criterion_main, BenchmarkId, Criterion};
use criterion_benchmark::{insertion_sort, stdlib_sort};

fn bench_sorting(c: &mut Criterion) {
    let size = 10_000usize;
    let sorted_input: Vec<u64> = (0..size as u64).collect();

    let mut group = c.benchmark_group("sorting_presorted");

    group.bench_with_input(BenchmarkId::new("insertion_sort", size), &sorted_input, |b, data| {
        b.iter(|| {
            let mut v = data.clone();
            black_box(insertion_sort(&mut v));
        });
    });

    group.bench_with_input(BenchmarkId::new("stdlib_sort", size), &sorted_input, |b, data| {
        b.iter(|| {
            let mut v = data.clone();
            black_box(stdlib_sort(&mut v));
        });
    });

    group.finish();
}

criterion_group!(benches, bench_sorting);
criterion_main!(benches);
```

## Run and Capture

```bash
cargo bench 2>&1 | tee bench_results.txt
```

## Expected Results

For pre-sorted 10,000-element input:

- `insertion_sort/10000`: ~20–50 µs (O(n) path — no swaps, one forward scan)
- `stdlib_sort/10000`: ~5–15 µs (TimSort detects the sorted run and skips merge)

Both are fast on sorted input. `sort_unstable` wins because Rust's standard library uses an adaptive algorithm (pdqsort) that detects sorted runs in O(n) time and runs near-instantly.

## Why `data.clone()` Inside the Closure

Each benchmark iteration must start with a fresh copy of `sorted_input`. If you mutated the same slice repeatedly, later iterations would be sorting an already-sorted slice (which they all are here, but that is by design). For random input benchmarks, without clone you would be sorting an increasingly sorted array, which skews results.

## Why `black_box`

`black_box` prevents the compiler from seeing that the result of `insertion_sort` is unused and optimizing the entire call away. Without it, the benchmark measures near-zero time because there is nothing left to execute.
