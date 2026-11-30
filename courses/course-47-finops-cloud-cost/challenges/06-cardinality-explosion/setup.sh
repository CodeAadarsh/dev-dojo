#!/usr/bin/env bash
# Plants metrics_defs.json, starter analysis.py, checker.py for "Cardinality Explosion".
# analysis.py is preserved on re-run.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/06-cardinality-explosion"
mkdir -p "$WORK"

# ── metrics_defs.json ─────────────────────────────────────────────────────────
# Cardinality math:
#   http_requests_total:         5 × 20 × 100           =     10,000 series
#   http_duration_seconds:       5 × 20 × 100 × 500     =  5,000,000 series  ← EXPLOSION
#   cache_hits_total:            3 × 2                  =          6 series
#   db_query_duration_seconds:   10000 × 3              =     30,000 series
#
#   Total:                                               =  5,040,006 series
#   Offending label: pod_name (adds 500x multiplier to http_duration_seconds)
#   Order of magnitude of total: 10^6 → magnitude = 6
cat > "$WORK/metrics_defs.json" << 'JSONEOF'
{
  "note": "Each metric's series count = product of all label cardinalities. Find the label that causes the explosion.",
  "pricing": {
    "cost_per_million_active_series_per_month": 0.15,
    "note": "Illustrative Grafana Cloud / Mimir pricing"
  },
  "metrics": [
    {
      "name": "http_requests_total",
      "type": "counter",
      "description": "Total HTTP requests by method, status code, and path",
      "labels": {
        "method":      { "cardinality": 5,   "example_values": ["GET", "POST", "PUT", "DELETE", "PATCH"] },
        "status_code": { "cardinality": 20,  "example_values": ["200", "201", "400", "401", "404", "500", "..."] },
        "path":        { "cardinality": 100, "example_values": ["/api/v1/users", "/api/v1/orders", "...", "/health"] }
      }
    },
    {
      "name": "http_request_duration_seconds",
      "type": "histogram",
      "description": "HTTP request latency — WARNING: pod_name label was added during a debugging session and never removed",
      "labels": {
        "method":      { "cardinality": 5,   "example_values": ["GET", "POST", "PUT", "DELETE", "PATCH"] },
        "status_code": { "cardinality": 20,  "example_values": ["200", "201", "400", "401", "404", "500", "..."] },
        "path":        { "cardinality": 100, "example_values": ["/api/v1/users", "/api/v1/orders", "..."] },
        "pod_name":    { "cardinality": 500, "example_values": ["api-7f4b2-xkz9p", "api-7f4b2-mn3qr", "...", "(one per pod)"] }
      }
    },
    {
      "name": "cache_hits_total",
      "type": "counter",
      "description": "Cache hits by cache type and outcome",
      "labels": {
        "cache_type": { "cardinality": 3, "example_values": ["redis", "memcached", "local"] },
        "outcome":    { "cardinality": 2, "example_values": ["hit", "miss"] }
      }
    },
    {
      "name": "db_query_duration_seconds",
      "type": "histogram",
      "description": "Database query latency by query hash and database name",
      "labels": {
        "query_hash": { "cardinality": 10000, "example_values": ["a1b2c3d4", "e5f6a7b8", "...", "(one per unique query)"] },
        "db_name":    { "cardinality": 3,     "example_values": ["orders", "users", "analytics"] }
      }
    }
  ]
}
JSONEOF

# ── starter analysis.py (preserved on re-run) ─────────────────────────────────
if [ ! -f "$WORK/analysis.py" ]; then
cat > "$WORK/analysis.py" << 'PYEOF'
#!/usr/bin/env python3
"""
analysis.py — identify the cardinality explosion label in metrics_defs.json.

Usage:
    cd ~/.kube-dojo-work/course-47/06-cardinality-explosion
    python3 analysis.py
    # Then: python3 checker.py
    # Then: bash courses/course-47-finops-cloud-cost/challenges/06-cardinality-explosion/verify.sh

Output: answers.json with:
    {
      "offending_metric": "metric_name",
      "offending_label":  "label_name",
      "series_count_per_metric": {"metric_name": series_count, ...},
      "total_series": integer,
      "series_magnitude": integer  (e.g. 6 for 10^6)
    }
"""
import json
import math
import os

WORK = os.path.dirname(os.path.abspath(__file__))
DEFS_FILE   = os.path.join(WORK, "metrics_defs.json")
OUTPUT_FILE = os.path.join(WORK, "answers.json")


def series_count(metric):
    """Return the total series count for a metric: product of all label cardinalities."""
    raise NotImplementedError("series_count: multiply together all label['cardinality'] values")


def find_offending_label(metric):
    """
    Return the label name that contributes the most multiplicative factor
    (the one with the highest cardinality).
    """
    raise NotImplementedError("find_offending_label: find the label with max cardinality in this metric")


def main():
    with open(DEFS_FILE) as f:
        data = json.load(f)

    metrics = data["metrics"]

    raise NotImplementedError(
        "Complete main():\n"
        "1. Compute series_count for each metric\n"
        "2. Find the metric with the highest series count → offending_metric\n"
        "3. Find the offending label within that metric → offending_label\n"
        "4. Sum all series counts → total_series\n"
        "5. Compute magnitude = floor(log10(total_series))\n"
        "6. Write answers.json"
    )


if __name__ == "__main__":
    main()
PYEOF
fi

# ── checker.py (always refreshed) ────────────────────────────────────────────
cat > "$WORK/checker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
checker.py — validates answers.json from analysis.py.

Reference:
  http_requests_total:         5 × 20 × 100           =    10,000
  http_request_duration_seconds: 5 × 20 × 100 × 500   = 5,000,000  ← offending
  cache_hits_total:            3 × 2                  =         6
  db_query_duration_seconds:   10000 × 3              =    30,000
  total:                                               = 5,040,006
  magnitude: floor(log10(5040006)) = floor(6.70) = 6
  offending metric: http_request_duration_seconds
  offending label:  pod_name

  Monthly cost at $0.15/M series:
    5,040,006 / 1,000,000 × $0.15 = $0.756/month ← near free
    BUT: at 5M series with 15-second scrape interval and 2 years retention,
    the query costs and storage become significant.
    If this team had 20 such services: 20 × 5M = 100M series → $15/month
    If 100 services: 500M series → $75/month in series cost alone,
    plus the query performance degradation (5M series per metric kills dashboards).
"""
import json
import math
import os
import sys

WORK = os.path.dirname(os.path.abspath(__file__))
OUTPUT_FILE = os.path.join(WORK, "answers.json")

EXPECTED_OFFENDING_METRIC = "http_request_duration_seconds"
EXPECTED_OFFENDING_LABEL  = "pod_name"
EXPECTED_TOTAL_SERIES     = 5040006
EXPECTED_MAGNITUDE        = 6

def fail(msg):
    print(f"  FAIL  {msg}")
    return False

def ok(msg):
    print(f"  ok    {msg}")
    return True

try:
    with open(OUTPUT_FILE) as f:
        ans = json.load(f)
except FileNotFoundError:
    print("answers.json not found — run analysis.py first.")
    sys.exit(1)
except json.JSONDecodeError as e:
    print(f"answers.json is not valid JSON: {e}")
    sys.exit(1)

results = []

om = ans.get("offending_metric", "")
ol = ans.get("offending_label", "")
ts = ans.get("total_series", 0)
mg = ans.get("series_magnitude", -1)

if om == EXPECTED_OFFENDING_METRIC:
    results.append(ok(f"offending_metric: {om}"))
else:
    results.append(fail(f"offending_metric: '{om}'  (expected '{EXPECTED_OFFENDING_METRIC}')"))

if ol == EXPECTED_OFFENDING_LABEL:
    results.append(ok(f"offending_label: {ol}"))
else:
    results.append(fail(f"offending_label: '{ol}'  (expected '{EXPECTED_OFFENDING_LABEL}')"))

if abs(int(ts) - EXPECTED_TOTAL_SERIES) <= EXPECTED_TOTAL_SERIES * 0.01:
    results.append(ok(f"total_series: {ts:,}  (expected {EXPECTED_TOTAL_SERIES:,})"))
else:
    results.append(fail(f"total_series: {ts:,}  (expected {EXPECTED_TOTAL_SERIES:,})"))

if int(mg) == EXPECTED_MAGNITUDE:
    results.append(ok(f"series_magnitude: {mg}  (10^{mg} = {10**int(mg):,})"))
else:
    results.append(fail(f"series_magnitude: {mg}  (expected {EXPECTED_MAGNITUDE})"))

if all(results):
    cost = EXPECTED_TOTAL_SERIES / 1_000_000 * 0.15
    print(f"\n  Monthly cost at $0.15/M series: ${cost:.2f}/month for this single metric")
    print(f"  At 100 services with similar cardinality: ${cost*100:.0f}/month")
    print("\nAll checks passed. Run verify.sh to get the flag.")
    sys.exit(0)
else:
    print("\nSome checks failed. Re-read metrics_defs.json and check your cardinality math.")
    sys.exit(1)
PYEOF

echo
echo "Work directory : $WORK"
echo "Files:"
echo "  metrics_defs.json — 4 Prometheus metric definitions with label cardinalities"
echo "  analysis.py       — YOUR script to implement"
echo "  checker.py        — validates answers.json"
echo
echo "Quick start:"
echo "  cd $WORK"
echo "  python3 -c \"import json; d=json.load(open('metrics_defs.json')); [print(m['name'], m['labels'].keys()) for m in d['metrics']]\""
echo "  # Implement analysis.py, then:"
echo "  python3 analysis.py && python3 checker.py"
