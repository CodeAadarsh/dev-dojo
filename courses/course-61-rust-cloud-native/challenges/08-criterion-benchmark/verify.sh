#!/usr/bin/env bash
# Verifier for challenge 08-criterion-benchmark
set -uo pipefail

SLUG="08-criterion-benchmark"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
RESULTS="$WORK/bench_results.txt"
FLAG='KUBE{criterion_bench_measured}'

fail() { echo "FAIL: $1" >&2; exit 1; }

[[ -d "$WORK" ]]                     || fail "work directory missing — run setup.sh first"
[[ -f "$WORK/benches/sorting_bench.rs" ]] || fail "benches/sorting_bench.rs missing"

grep -q "TODO:" "$WORK/benches/sorting_bench.rs" && fail "benches/sorting_bench.rs still contains TODO comments — implement the benchmarks"

[[ -f "$RESULTS" ]] || fail "bench_results.txt not found — run: cargo bench 2>&1 | tee bench_results.txt"

echo "Checking bench_results.txt for measured output..."

grep -qi "insertion_sort" "$RESULTS" || fail "bench_results.txt does not contain 'insertion_sort' measurements"
grep -qi "stdlib_sort"    "$RESULTS" || fail "bench_results.txt does not contain 'stdlib_sort' measurements"

# Look for Criterion's measurement lines (time:, thrpt:, or ns/iter)
grep -qE "(time:|ns/iter|thrpt:)" "$RESULTS" || fail "bench_results.txt does not contain Criterion measurement lines — did the benchmark actually run?"

echo "Both insertion_sort and stdlib_sort benchmarks are present and measured."
echo
echo "Benchmark verified. Submit this flag:"
echo
echo "    $FLAG"