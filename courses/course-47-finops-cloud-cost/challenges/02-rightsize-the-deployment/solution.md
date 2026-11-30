# Solution: Rightsize the Deployment

## The completed rightsize.py

```python
#!/usr/bin/env python3
import csv
import json
import os

WORK = os.path.dirname(os.path.abspath(__file__))
METRICS_FILE = os.path.join(WORK, "metrics.csv")
OUTPUT_FILE = os.path.join(WORK, "recommendation.json")

HEADROOM = 1.20
MEM_ALIGN = 16


def compute_p99(values: list) -> float:
    sorted_vals = sorted(values)
    idx = int(0.99 * len(sorted_vals))
    return sorted_vals[idx]


def round_up_to_multiple(value: int, multiple: int) -> int:
    return value + (multiple - value % multiple) % multiple


def main():
    cpu_readings = []
    mem_readings = []

    with open(METRICS_FILE) as f:
        reader = csv.DictReader(f)
        for row in reader:
            cpu_readings.append(int(row["cpu_m"]))
            mem_readings.append(int(row["mem_mib"]))

    p99_cpu = compute_p99(cpu_readings)
    p99_mem = compute_p99(mem_readings)

    cpu_request = int(p99_cpu * HEADROOM)
    mem_request = round_up_to_multiple(int(p99_mem * HEADROOM), MEM_ALIGN)

    recommendation = {
        "service": "order-processor",
        "cpu_request_m": cpu_request,
        "memory_request_mib": mem_request,
    }

    with open(OUTPUT_FILE, "w") as f:
        json.dump(recommendation, f, indent=2)

    print(f"p99 CPU:    {p99_cpu}m  → request: {cpu_request}m")
    print(f"p99 Memory: {p99_mem} MiB → request: {mem_request} MiB")
    print(f"Written: {OUTPUT_FILE}")


if __name__ == "__main__":
    main()
```

## Expected output

```
p99 CPU:    300m  → request: 360m
p99 Memory: 240 MiB → request: 288 MiB
Written: ~/.kube-dojo-work/course-47/02-rightsize-the-deployment/recommendation.json
```

## Why each step is correct

**p99 at index int(0.99 × 504) = 498:**
- 490 readings at 170m (the baseline), 9 at 300m, 5 at 400m
- Sorted, positions 490–498 = 300m
- Position 498 → p99 = 300m

**20% headroom:**
- 300m × 1.20 = 360m — this is the CPU request
- 240 MiB × 1.20 = 288 MiB — 288 is already 16-MiB aligned (288 / 16 = 18 exactly)

**The resulting Kubernetes resource spec:**
```yaml
resources:
  requests:
    cpu: "360m"
    memory: "288Mi"
  limits:
    cpu: "1080m"     # 3× requests — allow bursting without hard-throttling latency-sensitive services
    memory: "384Mi"  # requests + 33% — prevents OOM kill on small memory spikes
```

## The business impact

Before rightsizing: `cpu: 1000m, memory: 512Mi` per pod  
After rightsizing: `cpu: 360m, memory: 288Mi` per pod

```
Before:  48 pods × 1000m = 48,000m = 48 vCPU requested
After:   48 pods × 360m  = 17,280m = 17.3 vCPU requested

Node type: m5.xlarge (3.6 vCPU allocatable per node)
Before: ceil(48,000m / 3,600m) = 14 nodes × $0.096 × 730h = $981/month
After:  ceil(17,280m / 3,600m) = 5 nodes × $0.096 × 730h = $351/month

Savings: $630/month on this one service alone.
```

Scale this across 20 services and the savings compound fast.

## Common mistakes

1. **Using max instead of p99**: max=400m → request=480m. Over-provisions for the 5 spikiest hours while costing 33% more than p99 approach.
2. **Not applying headroom**: p99=300m → request=300m. Technically correct but leaves zero margin for measurement gaps; occasional throttling under moderate load spikes.
3. **Per-pod p99 instead of aggregate**: If you compute p99 per pod then take the max, you end up with the p99 of the spikiest pod, not the fleet. The aggregate p99 represents the actual risk of scheduling failure.
4. **Rounding down**: Rounding to `floor(p99 * headroom)` violates "must not under-request" — the verifier checks this explicitly.
