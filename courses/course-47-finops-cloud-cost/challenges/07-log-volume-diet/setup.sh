#!/usr/bin/env bash
# Plants logs.txt, starter filter.py, checker.py for "Log Volume Diet".
# filter.py is preserved on re-run.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/07-log-volume-diet"
mkdir -p "$WORK"

# ── generate logs.txt via Python ─────────────────────────────────────────────
# Log distribution (1000 lines total):
#   DEBUG: 600 lines (60%)
#   INFO:  200 lines (20%)
#   WARN:  100 lines (10%)
#   ERROR:  80 lines ( 8%)
#   FATAL:  20 lines ( 2%)
#
# Target: cut volume ≥60% while preserving all ERROR and FATAL lines.
# A correct filter drops all DEBUG + 90% of INFO:
#   Dropped: 600 DEBUG + 180 INFO = 780 lines (78% volume reduction ✓)
#   Kept: 20 INFO + 100 WARN + 80 ERROR + 20 FATAL = 220 lines
#   ERROR+FATAL preserved: 100/100 ✓
python3 << 'PYEOF'
import os

work = os.path.expanduser("~/.kube-dojo-work/course-47/07-log-volume-diet")
outfile = os.path.join(work, "logs.txt")

lines = []

# Generate the logs in a realistic order (time-ordered, mixed levels)
# Using a fixed deterministic pattern for reproducibility

services = ["api-gateway", "order-service", "payment-service", "inventory-svc", "user-service"]
errors_msgs = [
    "NullPointerException in OrderProcessor.processOrder() at line 247",
    "Connection pool exhausted: max_pool_size=50 exceeded",
    "Redis timeout after 5000ms: PING failed",
    "Kafka consumer lag exceeded 100000 messages on partition 3",
    "Database deadlock detected on orders table, transaction rolled back",
    "HTTP 503 from upstream payment-gateway after 3 retries",
    "Circuit breaker OPEN for inventory-service: failure rate 65%",
    "Memory pressure: heap usage at 94%, forcing GC",
]
fatal_msgs = [
    "FATAL: OOMKilled — heap dump written to /tmp/heapdump-20261028.hprof",
    "FATAL: Kubernetes liveness probe failed 3 times, pod restarting",
]
warn_msgs = [
    "Slow query detected: SELECT * FROM orders WHERE user_id=? took 2340ms",
    "JWT token expiring in 5 minutes for session abc123",
    "Retry attempt 2/3 for payment gateway request",
    "Cache miss rate above threshold: 45% (threshold: 30%)",
    "Disk usage at 78% on /var/log — consider log rotation",
]
info_msgs = [
    "Request processed: POST /api/v1/orders 200 OK in 142ms",
    "Cache warmed: 15,420 entries loaded in 2.1s",
    "Health check passed: all 5 dependencies responding",
    "Scheduled job completed: cleanup_expired_sessions removed 1,240 records",
    "Config reloaded: feature_flags updated",
]
debug_msgs = [
    "SQL: SELECT id, name, price FROM products WHERE category_id=42 (cached=false)",
    "Cache lookup: key=user:12345:profile hit=false",
    "Serializing response: Order{id=98765, items=3, total=$142.50}",
    "HTTP client pool: active=12, idle=38, waiting=0",
    "Entering processPayment() with amount=142.50 currency=USD",
    "Redis GET user:session:abc123 -> HIT (ttl=3421s)",
    "Deserialized 847 bytes from Kafka partition-7 offset-209384",
    "DB connection acquired from pool: pool_id=3, conn_id=47",
]

timestamp_base = 1730000000
line_counter = [0]

def make_line(level, msg_pool, idx, svc_idx):
    ts = timestamp_base + line_counter[0] * 3
    svc = services[svc_idx % len(services)]
    msg = msg_pool[idx % len(msg_pool)]
    line_counter[0] += 1
    return f"[{ts}] {level:5s} {svc} — {msg}"

result = []

# Interleave in a realistic pattern (200 "blocks" of 5 lines each)
for block in range(200):
    # 3 DEBUG per block = 600 total
    for i in range(3):
        result.append(make_line("DEBUG", debug_msgs, block*3+i, block+i))
    # 1 INFO per block = 200 total
    result.append(make_line("INFO", info_msgs, block, block))

# WARN lines: 100 total (one every 2 blocks, appended separately to avoid extra DEBUG)
for block in range(0, 200, 2):
    result.append(make_line("WARN", warn_msgs, block//2, block))

# Add ERROR lines (80 total)
for i in range(80):
    result.append(make_line("ERROR", errors_msgs, i, i))

# Add FATAL lines (20 total)
for i in range(20):
    result.append(make_line("FATAL", fatal_msgs, i, i))

# Shuffle to mix levels (using fixed seed via index-based interleaving, not random)
# Interleave: take every 5th line from each bucket to simulate realistic ordering
# For simplicity, keep them in the structured order (level-grouped is fine for filtering tests)

with open(outfile, "w") as f:
    f.write("\n".join(result) + "\n")

# Verify counts
counts = {}
for line in result:
    for level in ["DEBUG", "INFO", "WARN", "ERROR", "FATAL"]:
        if f" {level} " in line or f" {level}\t" in line or f"] {level} " in line:
            counts[level] = counts.get(level, 0) + 1
            break

total = len(result)
print(f"Generated {total} log lines:")
for level in ["DEBUG", "INFO", "WARN", "ERROR", "FATAL"]:
    c = counts.get(level, 0)
    print(f"  {level:5s}: {c:4d} ({c/total*100:.1f}%)")
PYEOF

# ── starter filter.py (preserved on re-run) ───────────────────────────────────
if [ ! -f "$WORK/filter.py" ]; then
cat > "$WORK/filter.py" << 'PYEOF'
#!/usr/bin/env python3
"""
filter.py — reduce log volume by >= 60% while preserving all ERROR+ lines.

Usage:
    cd ~/.kube-dojo-work/course-47/07-log-volume-diet
    python3 filter.py
    python3 checker.py
    bash courses/course-47-finops-cloud-cost/challenges/07-log-volume-diet/verify.sh

Input:   logs.txt    (1000 log lines)
Output:  filtered_logs.txt

Requirements:
  1. Volume reduction >= 60% (keep at most 400 of the 1000 lines)
  2. ALL ERROR lines must be preserved (zero loss)
  3. ALL FATAL lines must be preserved (zero loss)
  4. WARN lines: preserve all (they're valuable for debugging)
  5. INFO lines: sample at <= 10% (keep ~20 of 200)
  6. DEBUG lines: drop all (zero value in production)

Sampling must be DETERMINISTIC — same output on each run (use a counter, not random).
"""
import os

WORK = os.path.dirname(os.path.abspath(__file__))
INPUT_FILE  = os.path.join(WORK, "logs.txt")
OUTPUT_FILE = os.path.join(WORK, "filtered_logs.txt")

INFO_SAMPLE_RATE = 0.10   # keep 10% of INFO lines


def get_level(line: str) -> str:
    """Extract log level from a line like '[timestamp] LEVEL service — message'."""
    raise NotImplementedError("get_level: parse the level from the line format '[ts] LEVEL svc — msg'")


def should_keep(line: str, info_counter: list) -> bool:
    """
    Return True if this line should be kept.
    - ERROR, FATAL, WARN: always keep
    - INFO: keep every 10th line (use info_counter[0] as a counter, increment each INFO line)
    - DEBUG: always drop
    """
    raise NotImplementedError("should_keep: implement the sampling logic using get_level()")


def main():
    with open(INPUT_FILE) as f:
        lines = [line.rstrip('\n') for line in f if line.strip()]

    info_counter = [0]
    kept = []
    for line in lines:
        if should_keep(line, info_counter):
            kept.append(line)

    raise NotImplementedError(
        "Complete main():\n"
        "1. Write kept lines to OUTPUT_FILE\n"
        "2. Print stats: total lines, kept lines, reduction %, ERROR/FATAL counts in output"
    )


if __name__ == "__main__":
    main()
PYEOF
fi

# ── checker.py (always refreshed) ────────────────────────────────────────────
cat > "$WORK/checker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
checker.py — validates filtered_logs.txt from filter.py.

Checks:
  1. filtered_logs.txt exists
  2. Volume reduction >= 60% (at most 400 lines kept of 1000)
  3. All ERROR lines from input appear in output (zero loss)
  4. All FATAL lines from input appear in output (zero loss)
"""
import os
import sys

WORK = os.path.dirname(os.path.abspath(__file__))
INPUT_FILE  = os.path.join(WORK, "logs.txt")
OUTPUT_FILE = os.path.join(WORK, "filtered_logs.txt")

MIN_REDUCTION = 0.60   # 60% volume cut

def fail(msg):
    print(f"  FAIL  {msg}")
    return False

def ok(msg):
    print(f"  ok    {msg}")
    return True

def get_level(line):
    parts = line.split()
    for i, p in enumerate(parts):
        if p in ("DEBUG", "INFO", "WARN", "ERROR", "FATAL"):
            return p
    return "UNKNOWN"

try:
    with open(INPUT_FILE) as f:
        input_lines = [l.rstrip('\n') for l in f if l.strip()]
    with open(OUTPUT_FILE) as f:
        output_lines = [l.rstrip('\n') for l in f if l.strip()]
except FileNotFoundError as e:
    print(f"File not found: {e}")
    sys.exit(1)

results = []

# Volume reduction check
total_in  = len(input_lines)
total_out = len(output_lines)
reduction = (total_in - total_out) / total_in
if reduction >= MIN_REDUCTION:
    results.append(ok(f"Volume reduction: {reduction*100:.1f}%  ({total_in} → {total_out} lines, threshold: ≥{int(MIN_REDUCTION*100)}%)"))
else:
    results.append(fail(f"Volume reduction: {reduction*100:.1f}%  ({total_in} → {total_out} lines, need ≥{int(MIN_REDUCTION*100)}%)"))

# ERROR preservation check
input_errors  = set(l for l in input_lines  if get_level(l) == "ERROR")
output_errors = set(l for l in output_lines if get_level(l) == "ERROR")
missing_errors = input_errors - output_errors
if not missing_errors:
    results.append(ok(f"ERROR preservation: all {len(input_errors)} ERROR lines preserved"))
else:
    results.append(fail(f"ERROR preservation: {len(missing_errors)} ERROR lines missing from output"))

# FATAL preservation check
input_fatals  = set(l for l in input_lines  if get_level(l) == "FATAL")
output_fatals = set(l for l in output_lines if get_level(l) == "FATAL")
missing_fatals = input_fatals - output_fatals
if not missing_fatals:
    results.append(ok(f"FATAL preservation: all {len(input_fatals)} FATAL lines preserved"))
else:
    results.append(fail(f"FATAL preservation: {len(missing_fatals)} FATAL lines missing from output"))

# Cost calculation
cost_per_gb = 0.50
bytes_in  = sum(len(l)+1 for l in input_lines)
bytes_out = sum(len(l)+1 for l in output_lines)
# Extrapolate to daily volume: treat input as 1 day's sample
# (100 GB/day / 1000 lines = 100 MB/line... too big, let's just show the ratio)
print(f"\n  Input:  {total_in} lines ({bytes_in/1024:.1f} KB)")
print(f"  Output: {total_out} lines ({bytes_out/1024:.1f} KB)")
print(f"  Cost saving at $0.50/GB: {(bytes_in - bytes_out)/bytes_in*100:.1f}% of ingest cost avoided")

if all(results):
    print("\nAll checks passed. Run verify.sh to get the flag.")
    sys.exit(0)
else:
    print("\nSome checks failed. Re-read brief.md and check your filter logic.")
    sys.exit(1)
PYEOF

echo
echo "Work directory : $WORK"
echo "Files:"
echo "  logs.txt      — 1000 log lines (DEBUG/INFO/WARN/ERROR/FATAL)"
echo "  filter.py     — YOUR filter script"
echo "  checker.py    — validates filtered_logs.txt"
echo
echo "Quick start:"
echo "  cd $WORK"
echo "  grep -c 'DEBUG\|INFO\|WARN\|ERROR\|FATAL' logs.txt"
echo "  python3 filter.py && python3 checker.py"
