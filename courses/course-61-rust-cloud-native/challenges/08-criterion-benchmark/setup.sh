#!/usr/bin/env bash
# Setup for challenge 08-criterion-benchmark
set -euo pipefail

SLUG="08-criterion-benchmark"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
mkdir -p "$WORK/src" "$WORK/benches"

cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "criterion-benchmark"
version = "0.1.0"
edition = "2021"

[dependencies]

[dev-dependencies]
criterion = { version = "0.5", features = ["html_reports"] }

[[bench]]
name = "sorting_bench"
harness = false
EOF

cat > "$WORK/src/lib.rs" << 'EOF'
/// Insertion sort — O(n^2) worst case, O(n) for already-sorted input.
pub fn insertion_sort(data: &mut Vec<u64>) {
    for i in 1..data.len() {
        let key = data[i];
        let mut j = i;
        while j > 0 && data[j - 1] > key {
            data[j] = data[j - 1];
            j -= 1;
        }
        data[j] = key;
    }
}

/// Standard library unstable sort — adaptive, typically O(n log n).
pub fn stdlib_sort(data: &mut Vec<u64>) {
    data.sort_unstable();
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_insertion_sort_correctness() {
        let mut v = vec![5, 2, 8, 1, 9, 3];
        insertion_sort(&mut v);
        assert_eq!(v, vec![1, 2, 3, 5, 8, 9]);
    }

    #[test]
    fn test_stdlib_sort_correctness() {
        let mut v = vec![5, 2, 8, 1, 9, 3];
        stdlib_sort(&mut v);
        assert_eq!(v, vec![1, 2, 3, 5, 8, 9]);
    }
}
EOF

# Stub benchmark file — learner must fill in the Criterion benchmark
cat > "$WORK/benches/sorting_bench.rs" << 'EOF'
use criterion::{black_box, criterion_group, criterion_main, BenchmarkId, Criterion};
use criterion_benchmark::{insertion_sort, stdlib_sort};

fn bench_sorting(c: &mut Criterion) {
    let size = 10_000usize;
    // Pre-sorted input: [0, 1, 2, ..., 9999]
    let sorted_input: Vec<u64> = (0..size as u64).collect();

    let mut group = c.benchmark_group("sorting_presorted");

    // TODO: add a benchmark named BenchmarkId::new("insertion_sort", size) that:
    //   - Clones sorted_input inside the bench closure (so each iter starts with sorted data)
    //   - Calls insertion_sort(&mut cloned) inside black_box
    // TODO: add a benchmark named BenchmarkId::new("stdlib_sort", size) that does the same
    //   but calls stdlib_sort instead.
    //
    // Pattern:
    //   group.bench_with_input(BenchmarkId::new("name", size), &sorted_input, |b, data| {
    //       b.iter(|| {
    //           let mut v = data.clone();
    //           black_box(insertion_sort(&mut v));
    //       });
    //   });

    group.finish();
}

criterion_group!(benches, bench_sorting);
criterion_main!(benches);
EOF

echo "Setup complete: $WORK"
echo ""
echo "Steps:"
echo "  1. Implement the TODO in benches/sorting_bench.rs"
echo "  2. cargo bench 2>&1 | tee bench_results.txt"
echo "  3. bash verify.sh"