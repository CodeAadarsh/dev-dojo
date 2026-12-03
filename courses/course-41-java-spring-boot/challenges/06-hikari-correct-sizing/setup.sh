#!/usr/bin/env bash
# Plants the HikariCP sizing reference materials and answer-check script.
# Idempotent — re-running overwrites all files.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/06-hikari-correct-sizing"
mkdir -p "$WORK"

# ── workload.md ────────────────────────────────────────────────────────────────
cat > "$WORK/workload.md" << 'EOF'
# Workload Specification

Service: SAP S/4HANA Cloud Procurement API

| Parameter               | Value                        |
|-------------------------|------------------------------|
| Container vCPU count    | 8                            |
| Peak request rate       | 500 requests/second          |
| DB calls per request    | 1 (one SELECT per request)   |
| Average DB query time   | 20 ms (p99 at JDBC driver)   |
| DB storage type         | PostgreSQL, 4-spindle SSD    |
| Current maximumPoolSize | 100 (causing connection OOM) |

The DB DBA confirms: PostgreSQL is burning CPU on connection management, not query execution.
Your task: compute the correct maximumPoolSize and submit via ./submit-answer.sh
EOF

# ── formulas.md ────────────────────────────────────────────────────────────────
cat > "$WORK/formulas.md" << 'EOF'
# Connection Pool Sizing Formulas

## Little's Law

Little's Law from queueing theory states that for a stable system:

    N = λ × W

Where:
- N = number of concurrent requests in the system (= pool size needed)
- λ = arrival rate (requests per second)
- W = average service time (seconds)

This gives the **minimum** pool size to handle the load with zero queuing at steady state.

### Example (different workload — for reference)
- λ = 200 req/s
- W = 50 ms = 0.050 s
- N = 200 × 0.050 = 10 connections

---

## Wooldridge Connection Pool Formula

From the HikariCP documentation, citing a formula by Oracle DB performance consultant:

    pool_size = (core_count × 2) + effective_spindle_count

Where:
- core_count = number of CPU cores available to the application server
- effective_spindle_count = number of disk spindles on the DB server (use the actual spindle count for SATA SSD arrays; use 1 for NVMe or cloud-managed SSDs; use the actual count for mechanical HDDs)

This gives a **ceiling** — the maximum useful pool size beyond which additional connections provide no throughput gain and only add overhead.

### Example (different workload)
- core_count = 4
- effective_spindle_count = 2 (mechanical HDD RAID-1)
- pool_size = (4 × 2) + 2 = 10

---

## Combining both

1. Apply Little's Law to get the demand-driven minimum
2. Apply Wooldridge to get the hardware-driven ceiling
3. Add 10–20% headroom to the Little's Law result for burst tolerance
4. The final pool size is: min(Little's_result + headroom, Wooldridge_ceiling)

Do not exceed the Wooldridge ceiling — adding more connections beyond it degrades throughput.
EOF

# ── submit-answer.sh ───────────────────────────────────────────────────────────
cat > "$WORK/submit-answer.sh" << 'EOF'
#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ $# -ne 1 ]; then
  echo "Usage: ./submit-answer.sh <pool_size>"
  exit 1
fi

answer="$1"

if ! echo "$answer" | grep -qE '^[0-9]+$'; then
  echo "Answer must be a positive integer."
  exit 1
fi

if [ "$answer" -ge 10 ] && [ "$answer" -le 14 ]; then
  echo
  echo "Correct. Here is your flag:"
  echo
  cat "$WORK_DIR/.flag"
  echo
else
  echo
  echo "Incorrect answer: $answer"
  echo
  if [ "$answer" -gt 14 ]; then
    echo "Too high. Hint: apply Little's Law first. λ=500 req/s, W=20ms=0.020s. What is N?"
    echo "Wooldridge ceiling: (8 cores × 2) + 4 spindles = ?"
  else
    echo "Too low. Add 10-20% headroom to your Little's Law result for burst tolerance."
  fi
fi
EOF

chmod +x "$WORK/submit-answer.sh"

# ── .flag ──────────────────────────────────────────────────────────────────────
printf '%s' 'KUBE{little_s_law_sizes_the_pool}' > "$WORK/.flag"

echo
echo "Work directory : $WORK"
echo
echo "Files planted:"
echo "  workload.md    — the service workload specification"
echo "  formulas.md    — Little's Law + Wooldridge formula reference"
echo
echo "Compute the correct maximumPoolSize, then:"
echo "  cd $WORK"
echo "  ./submit-answer.sh <number>"
