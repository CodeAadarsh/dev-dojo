# Challenge: Criterion Benchmark

## Objective

The scaffold provides two sorting implementations: a naive insertion sort and the standard library's `sort_unstable`. Your job is to:

1. Write a Criterion benchmark that measures both on a pre-sorted input of 10,000 elements
2. Run the benchmark and save the output to `bench_results.txt`
3. Verify that the results show both algorithms were measured (the verifier parses the file)

## Why This Matters

For already-sorted input, insertion sort is O(n) — it makes one pass with no swaps. `sort_unstable` uses an adaptive algorithm (Timsort-inspired) that also detects sorted runs. Measuring both reveals where naive implementations can be competitive.

## Setup

```bash
bash ~/.kube-dojo-work/rust-cloud-native/08-criterion-benchmark/setup.sh
```

## Expected Deliverables

1. Implement `benches/sorting_bench.rs` using Criterion
2. Run `cargo bench 2>&1 | tee bench_results.txt`
3. The benchmark must measure both `insertion_sort` and `stdlib_sort` for pre-sorted input

## Verification

```bash
bash verify.sh
```
