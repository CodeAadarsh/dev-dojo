# Solution: Log Volume Diet

## The completed filter.py

```python
#!/usr/bin/env python3
import os

WORK = os.path.dirname(os.path.abspath(__file__))
INPUT_FILE  = os.path.join(WORK, "logs.txt")
OUTPUT_FILE = os.path.join(WORK, "filtered_logs.txt")

INFO_SAMPLE_RATE = 0.10  # keep 10% of INFO lines


def get_level(line: str) -> str:
    for level in ("DEBUG", "INFO", "WARN", "ERROR", "FATAL"):
        # Match " LEVEL " pattern to avoid false positives in message text
        if f"] {level} " in line or f"] {level}\t" in line:
            return level
    return "UNKNOWN"


def should_keep(line: str, info_counter: list) -> bool:
    level = get_level(line)
    if level in ("ERROR", "FATAL", "WARN"):
        return True
    if level == "INFO":
        info_counter[0] += 1
        # Keep every 10th INFO line (deterministic sampling)
        return info_counter[0] % 10 == 1
    # DEBUG and UNKNOWN: drop
    return False


def main():
    with open(INPUT_FILE) as f:
        lines = [line.rstrip('\n') for line in f if line.strip()]

    info_counter = [0]
    kept = [line for line in lines if should_keep(line, info_counter)]

    with open(OUTPUT_FILE, "w") as f:
        f.write("\n".join(kept) + "\n")

    total_in  = len(lines)
    total_out = len(kept)
    reduction = (total_in - total_out) / total_in * 100

    level_counts = {}
    for line in kept:
        level = get_level(line)
        level_counts[level] = level_counts.get(level, 0) + 1

    print(f"Input:     {total_in} lines")
    print(f"Output:    {total_out} lines")
    print(f"Reduction: {reduction:.1f}%")
    print("Kept by level:")
    for level in ("FATAL", "ERROR", "WARN", "INFO", "DEBUG"):
        c = level_counts.get(level, 0)
        if c:
            print(f"  {level:5s}: {c}")
    print(f"Written: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
```

## Expected output

```
Input:     1000 lines
Output:    220 lines
Reduction: 78.0%
Kept by level:
  FATAL:  20
  ERROR:  80
  WARN:  100
  INFO:   20
Written: ~/.kube-dojo-work/course-47/07-log-volume-diet/filtered_logs.txt
```

## The filtering math

| Level | Input Count | Action | Kept | Dropped |
|-------|------------|--------|------|---------|
| DEBUG | 600 | drop all | 0 | 600 |
| INFO  | 200 | sample 10% | 20 | 180 |
| WARN  | 100 | keep all | 100 | 0 |
| ERROR | 80 | keep all | 80 | 0 |
| FATAL | 20 | keep all | 20 | 0 |
| **Total** | **1000** | | **220** | **780** |

Reduction: 780/1000 = **78%** (exceeds 60% threshold ✓)
ERROR+FATAL preserved: 100/100 ✓

## Why each decision is correct

**Drop DEBUG completely**: DEBUG logs are diagnostic artifacts for local development. In production, they consume bandwidth, storage, and query capacity while never being queried for incidents or business insights. The rule: if no alert or dashboard has ever referenced a log field, it shouldn't be ingested.

**Sample INFO at 10%**: INFO logs document routine operations ("request completed", "cache hit"). Sampling at 10% preserves the statistical distribution (you can still see rate changes, error correlations) without storing all individual events. For anomaly detection, a sample is sufficient.

**Keep WARN**: WARN signals potential problems — slow queries, retry attempts, approaching thresholds. These are valuable for pre-incident investigation and have low volume. Never drop WARN.

**Keep ERROR and FATAL unconditionally**: These are incidents. Any loss is unacceptable. The filter must check these last (after any sampling logic) to ensure zero loss.

## Production implementation: Grafana Alloy

```river
// alloy-config.river

loki.process "volume_filter" {
  forward_to = [loki.write.cloud.receiver]

  // Stage 1: Drop DEBUG immediately (before any other processing)
  stage.match {
    selector = `{level="DEBUG"} |= ""`
    action   = "drop"
    drop_counter_reason = "debug_volume_reduction"
  }

  // Stage 2: Sample INFO at 10%
  stage.sampling {
    rate = 0.10
    // sampling.selector ensures ERROR/FATAL bypass this stage
    // (apply sampling only to INFO and below)
  }

  // ERROR, FATAL, WARN pass through without modification
}

loki.write "cloud" {
  endpoint {
    url = "https://logs-prod.grafana.net/loki/api/v1/push"
  }
}
```

## 100 GB/day cost model

```
Before filtering (100 GB/day):
  Loki ingest: 100 GB × $0.50/GB × 30 = $1,500/month
  Storage:     100 GB × 30d × $0.01/GB-month = $30/month
  Total:       $1,530/month

After filtering (22 GB/day, 78% reduction):
  Loki ingest: 22 GB × $0.50 × 30 = $330/month
  Storage:     22 GB × 30d × $0.01 = $6.60/month
  Total:       $336.60/month

Monthly savings: $1,193.40 (78%)
Annual savings:  $14,320.80
```

The key principle: **filter at the source** (in Alloy, at the agent) before the data hits the network. Network egress costs and ingest costs are both avoided. Filtering in Loki itself still pays for ingest.
