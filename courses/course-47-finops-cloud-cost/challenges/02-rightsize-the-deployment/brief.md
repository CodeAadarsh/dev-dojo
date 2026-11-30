# Rightsize the Deployment

A FinOps audit flags `order-processor` as 73% over-provisioned. The service was deployed 18 months ago with requests copied from a Stack Overflow answer: `cpu: 1000m, memory: 512Mi`. Traffic has grown, but the team never re-baselined.

The current cluster has 48 replicas running 24/7 on m5.xlarge nodes at $0.096/hr. If even half that over-provisioning is recovered, the team can run on 25% fewer nodes — saving $2,800/month.

Your job: analyze 7 days of pod metrics and produce a defensible rightsizing recommendation.

## Work directory

```
~/.kube-dojo-work/course-47/02-rightsize-the-deployment/
├── metrics.csv       ← 7 days of hourly pod metrics (3 pods × 168 hours = 504 rows)
├── rightsize.py      ← YOUR script to complete
└── checker.py        ← validates your recommendation (run this locally)
```

## Prerequisites

Python 3 in `PATH`. No third-party packages. `csv`, `json`, `math`, `statistics` are all stdlib.

## metrics.csv format

```
timestamp,pod,cpu_m,mem_mib
2026-10-01T00:00:00Z,order-processor-0,170,180
2026-10-01T00:00:00Z,order-processor-1,170,180
2026-10-01T00:00:00Z,order-processor-2,170,180
...
```

- `cpu_m`: CPU usage in millicores
- `mem_mib`: Memory usage in MiB

## Mission

Complete `rightsize.py` to:
1. Read `metrics.csv`
2. Compute **p99** CPU (millicores) across all pods and all 504 readings
3. Compute **p99** Memory (MiB) across all pods and all 504 readings
4. Apply **20% headroom** to each p99 value
5. Write `recommendation.json` with:

```json
{
  "service": "order-processor",
  "cpu_request_m": <integer millicores>,
  "memory_request_mib": <integer MiB>
}
```

## The rightsizing formula

```
p99 = sorted_values[int(0.99 * len(sorted_values))]  # index-based, not interpolated
cpu_request_m    = int(p99_cpu * 1.20)
memory_request_mib = int(p99_mem * 1.20) + (16 - int(p99_mem * 1.20) % 16) % 16
```

The memory formula rounds up to the next 16 MiB boundary (MiB-aligned, matches container runtime GC behavior).

**Why p99, not peak?** Setting requests to peak creates "peak provisioning" — your cluster is sized for Black Friday at all times. p99 means 99% of your hours are covered, and the 1% of spikes above requests will compete for available node capacity rather than being scheduled on empty headroom you're paying for.

**Why 20% headroom?** p99 is the boundary, not the ceiling. Headroom absorbs:
- Measurement granularity (1-minute scrapes miss sub-minute spikes)
- Request variance between pods (p99 of aggregate, not per-pod)
- Burst capacity for healthy operation under GC pauses or connection floods

## Verify checks

`verify.sh` checks:

1. `rightsize.py` exits 0
2. `recommendation.json` is valid JSON with the three required keys
3. `cpu_request_m` is within ±10% of the reference recommendation
4. `memory_request_mib` is within ±10% of the reference recommendation
5. `cpu_request_m` >= p99 of the training data (you must not under-request)

```bash
bash courses/course-47-finops-cloud-cost/challenges/02-rightsize-the-deployment/verify.sh
```

## Why this matters

A cluster running 48 × m5.xlarge at $0.096/hr × 730h = **$3,363/month** per node-tier.

If requests are over-stated by 70%, the cluster scheduler sees 70% of nodes as "full" even when CPU usage is at 30%. This prevents bin-packing and forces scale-out earlier than necessary.

The economic model:
```
wasted_nodes ≈ cluster_size × (1 - actual_usage / requested_cpu)
            ≈ 20 nodes × (1 - 0.30 / 1.0)
            ≈ 14 nodes × $0.096 × 730 = $1,006/month in preventable spend
```

Multiply by all services, and over-requesting is usually the #1 Kubernetes cost lever.
