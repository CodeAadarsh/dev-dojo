#!/usr/bin/env bash
# Plants metrics.csv, starter rightsize.py, and checker.py for "Rightsize the Deployment".
# rightsize.py is not overwritten if it already exists (preserve learner progress).
# metrics.csv and checker.py are always refreshed.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/02-rightsize-the-deployment"
mkdir -p "$WORK"

# ── generate metrics.csv via Python ──────────────────────────────────────────
python3 << 'PYEOF'
import csv
import os

work = os.path.expanduser("~/.kube-dojo-work/course-47/02-rightsize-the-deployment")
outfile = os.path.join(work, "metrics.csv")

# Dataset design:
# 3 pods × 168 hours = 504 total readings
# Pod 0 has the spikes; pods 1 and 2 have baseline usage.
#
# CPU distribution (sorted):
#   positions 0-489 (490 values): 170m
#   positions 490-498 (9 values): 300m  ← p99 at sorted index int(0.99*504)=498 → 300m
#   positions 499-503 (5 values): 400m
#
# Memory distribution (sorted):
#   positions 0-489 (490 values): 180 MiB
#   positions 490-498 (9 values): 240 MiB  ← p99 → 240 MiB
#   positions 499-503 (5 values): 290 MiB
#
# Resulting recommendations:
#   cpu_request_m    = int(300 * 1.20) = 360
#   memory_request_mib = int(240 * 1.20) = 288  (288 % 16 == 0, no rounding needed)

rows = []
# Pod 0: 154 baseline + 9 spike + 5 high-spike = 168 readings
for h in range(168):
    day = (h // 24) + 1
    hour = h % 24
    ts = f"2026-10-{day:02d}T{hour:02d}:00:00Z"
    if h < 154:
        cpu, mem = 170, 180
    elif h < 163:
        cpu, mem = 300, 240
    else:
        cpu, mem = 400, 290
    rows.append([ts, "order-processor-0", cpu, mem])

# Pods 1 and 2: all baseline
for pod_idx in [1, 2]:
    for h in range(168):
        day = (h // 24) + 1
        hour = h % 24
        ts = f"2026-10-{day:02d}T{hour:02d}:00:00Z"
        rows.append([ts, f"order-processor-{pod_idx}", 170, 180])

with open(outfile, "w", newline="") as f:
    writer = csv.writer(f)
    writer.writerow(["timestamp", "pod", "cpu_m", "mem_mib"])
    writer.writerows(rows)

print(f"Generated {len(rows)} rows in metrics.csv")

# Verify our own math
cpu_vals = sorted([r[2] for r in rows])
mem_vals = sorted([r[3] for r in rows])
p99_idx = int(0.99 * len(cpu_vals))
p99_cpu = cpu_vals[p99_idx]
p99_mem = mem_vals[p99_idx]
rec_cpu = int(p99_cpu * 1.20)
rec_mem = int(p99_mem * 1.20)
rec_mem_aligned = rec_mem + (16 - rec_mem % 16) % 16
print(f"p99 CPU = {p99_cpu}m  → recommendation = {rec_cpu}m")
print(f"p99 Mem = {p99_mem} MiB → recommendation = {rec_mem_aligned} MiB")
PYEOF

# ── starter rightsize.py (do not overwrite if exists) ─────────────────────────
if [ ! -f "$WORK/rightsize.py" ]; then
cat > "$WORK/rightsize.py" << 'PYEOF'
#!/usr/bin/env python3
"""
rightsize.py — analyze metrics.csv and write recommendation.json

Usage:
    cd ~/.kube-dojo-work/course-47/02-rightsize-the-deployment
    python3 rightsize.py
    cat recommendation.json

Then verify:
    bash courses/course-47-finops-cloud-cost/challenges/02-rightsize-the-deployment/verify.sh
"""
import csv
import json
import math
import os

WORK = os.path.dirname(os.path.abspath(__file__))
METRICS_FILE = os.path.join(WORK, "metrics.csv")
OUTPUT_FILE = os.path.join(WORK, "recommendation.json")

HEADROOM = 1.20   # 20% safety headroom above p99
MEM_ALIGN = 16    # round memory up to nearest 16 MiB


def compute_p99(values: list) -> float:
    """Return the p99 value using index-based percentile (no interpolation)."""
    raise NotImplementedError("compute_p99: sort the values, return value at index int(0.99 * len(values))")


def round_up_to_multiple(value: int, multiple: int) -> int:
    """Round value up to the next multiple of `multiple`."""
    raise NotImplementedError("round_up_to_multiple: use math.ceil or modulo arithmetic")


def main():
    cpu_readings = []
    mem_readings = []

    with open(METRICS_FILE) as f:
        reader = csv.DictReader(f)
        for row in reader:
            cpu_readings.append(int(row["cpu_m"]))
            mem_readings.append(int(row["mem_mib"]))

    raise NotImplementedError(
        "Complete the rightsizing logic:\n"
        "1. Call compute_p99(cpu_readings) → p99_cpu\n"
        "2. Call compute_p99(mem_readings) → p99_mem\n"
        "3. Apply HEADROOM multiplier\n"
        "4. Round memory up to MEM_ALIGN boundary\n"
        "5. Write recommendation.json"
    )


if __name__ == "__main__":
    main()
PYEOF
fi

# ── checker.py (always refreshed) ────────────────────────────────────────────
cat > "$WORK/checker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
checker.py — validates recommendation.json produced by rightsize.py.
Run this locally before verify.sh to see which checks pass.

Reference derivation:
  504 readings total (3 pods × 168 hours).
  CPU readings:  490 at 170m, 9 at 300m, 5 at 400m
  Memory readings: 490 at 180 MiB, 9 at 240 MiB, 5 at 290 MiB

  p99 index = int(0.99 * 504) = int(498.96) = 498
  sorted cpu values: [170m × 490, 300m × 9, 400m × 5]
  sorted_cpu[498] = 300m          ← p99

  sorted mem values: [180 × 490, 240 × 9, 290 × 5]
  sorted_mem[498] = 240 MiB       ← p99

  With 20% headroom:
    cpu_request_m    = int(300 * 1.20) = 360
    mem_before_align = int(240 * 1.20) = 288
    288 % 16 == 0  → no rounding needed
    memory_request_mib = 288

  Acceptable range (±10%):
    cpu_request_m:    [324, 396]
    memory_request_mib: [259, 317]
"""
import json
import os
import sys

WORK = os.path.dirname(os.path.abspath(__file__))
OUTPUT_FILE = os.path.join(WORK, "recommendation.json")

EXPECTED_CPU_M = 360
EXPECTED_MEM_MIB = 288
TOLERANCE = 0.10
P99_CPU_MIN = 300   # must not under-request below p99

def check(label, got, lo, hi):
    if lo <= got <= hi:
        print(f"  ok  {label}: {got}  (expected {lo}–{hi})")
        return True
    print(f"  FAIL  {label}: {got}  (expected {lo}–{hi})")
    return False

try:
    with open(OUTPUT_FILE) as f:
        rec = json.load(f)
except FileNotFoundError:
    print("recommendation.json not found — run rightsize.py first.")
    sys.exit(1)
except json.JSONDecodeError as e:
    print(f"recommendation.json is not valid JSON: {e}")
    sys.exit(1)

cpu = rec.get("cpu_request_m")
mem = rec.get("memory_request_mib")
svc = rec.get("service")

if cpu is None or mem is None or svc is None:
    print("recommendation.json is missing required keys: service, cpu_request_m, memory_request_mib")
    sys.exit(1)

results = [
    check("cpu_request_m",
          int(cpu),
          int(EXPECTED_CPU_M * (1 - TOLERANCE)),
          int(EXPECTED_CPU_M * (1 + TOLERANCE))),
    check("memory_request_mib",
          int(mem),
          int(EXPECTED_MEM_MIB * (1 - TOLERANCE)),
          int(EXPECTED_MEM_MIB * (1 + TOLERANCE))),
    check("cpu >= p99 (must not under-request)",
          int(cpu),
          P99_CPU_MIN,
          99999),
]

if all(results):
    savings_pct = round((1 - EXPECTED_CPU_M / 1000) * 100, 1)
    print(f"\n  CPU request reduced from 1000m → {cpu}m ({savings_pct}% reduction)")
    print("  All checks passed.")
    sys.exit(0)
else:
    print("\nOne or more checks failed. Re-read brief.md and check your p99 calculation.")
    sys.exit(1)
PYEOF

echo
echo "Work directory : $WORK"
echo
echo "Files:"
echo "  metrics.csv    — 504 hourly pod metrics (7 days × 3 pods)"
echo "  rightsize.py   — YOUR script to complete (NotImplementedError stubs)"
echo "  checker.py     — local validation (run before verify.sh)"
echo
echo "Quick start:"
echo "  cd $WORK"
echo "  python3 checker.py           # see what's expected"
echo "  # edit rightsize.py to implement the logic"
echo "  python3 rightsize.py         # run your script"
echo "  python3 checker.py           # check your output"
echo
echo "Verify + flag:"
echo "  bash courses/course-47-finops-cloud-cost/challenges/02-rightsize-the-deployment/verify.sh"
