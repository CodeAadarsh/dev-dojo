# Bin-Packing Efficiency

The Kubernetes scheduler bins-packs pods onto nodes based on resource requests. When you provision a cluster manually, you're doing the same math: which node types, and how many, minimizes cost while fitting all workloads?

Lyft's platform team saved 40% on cluster costs by switching from uniform node types to a mixed fleet — using compute-optimized instances for CPU-heavy services and memory-optimized instances for data aggregators. The savings come from fitting pod profiles to node profiles rather than over-provisioning headroom everywhere.

Your job: given 20 pods with CPU/memory requests, find a valid node allocation that fits all pods and costs less than $0.953/hr.

## Work directory

```
~/.kube-dojo-work/course-47/05-bin-packing-efficiency/
├── pods.json      ← 20 pods with cpu and memory_gib requests
├── nodes.json     ← 3 node types with allocatable capacity and cost
├── packer.py      ← YOUR allocator to implement
└── checker.py     ← validates allocation.json
```

## Pod inventory

```
Group A: 8 pods × (1.0 CPU, 2 GiB)   → 8.0 CPU,  16 GiB total
Group B: 8 pods × (0.5 CPU, 1 GiB)   → 4.0 CPU,   8 GiB total
Group C: 4 pods × (0.5 CPU, 4 GiB)   → 2.0 CPU,  16 GiB total
                                       ─────────────────────────
         Total:                        14.0 CPU,  40 GiB
```

## Node types

| Type | Allocatable CPU | Allocatable Memory | Cost/hr |
|------|-----------------|--------------------|---------|
| compute-s | 4.0 | 8 GiB | $0.192 |
| compute-m | 8.0 | 16 GiB | $0.384 |
| memory-m  | 4.0 | 24 GiB | $0.252 |

(Allocatable values already account for K8s overhead — no subtraction needed.)

## Naive allocations

**Naive: all compute-s (cheapest per hour):**
- CPU: ceil(14.0 / 4.0) = 4 nodes → 4 × $0.192 = $0.768/hr
- Memory: ceil(40 / 8.0) = 5 nodes → 5 × $0.192 = $0.960/hr
- Memory is the bottleneck: **5 × compute-s = $0.960/hr**

**Naive: all compute-m:**
- CPU: ceil(14/8) = 2 nodes → 2 × $0.384 = $0.768/hr
- Memory: ceil(40/16) = 3 nodes → **3 × compute-m = $1.152/hr** ← worse!

**Can we do better?** The Group C pods (4 × 0.5 CPU, 4 GiB) are memory-heavy relative to CPU. A `memory-m` node packs them efficiently. Meanwhile, Group A is CPU-proportional and fits compute-m perfectly.

## Verify checks

`verify.sh` checks:

1. All 20 pods are scheduled (no pod left out)
2. No node is overloaded (used_cpu ≤ allocatable_cpu, used_memory ≤ allocatable_memory)
3. Total hourly cost ≤ $0.953/hr (reference optimal $0.828 × 1.15)

```bash
bash courses/course-47-finops-cloud-cost/challenges/05-bin-packing-efficiency/verify.sh
```

## Output format (allocation.json)

```json
{
  "nodes": [
    {
      "node_id": "node-0",
      "node_type": "compute-m",
      "pods": ["api-worker-0", "api-worker-1"],
      "used_cpu": 2.0,
      "used_memory_gib": 4.0
    }
  ],
  "total_hourly_cost": 0.828
}
```

## Why bin-packing matters at scale

A 100-node cluster with 20% over-provisioning pays for 20 wasted nodes:

```
20 wasted nodes × $0.384/hr × 24 × 365 = $67,276/year
```

For a team running 500 services, this is table stakes. Karpenter's bin-packing logic (using the same First-Fit-Decreasing algorithm you'll implement) can automatically consolidate workloads onto fewer nodes and terminate empty ones. The algorithm here is exactly what Karpenter runs internally.

## Hint: approaching the optimal

Group pods by profile before assigning:
- Group A (1 CPU, 2 GiB) is CPU-proportional — 8 fit perfectly on one compute-m (8 CPU, 16 GiB)
- Group C (0.5 CPU, 4 GiB) is memory-heavy — 4 GiB each fits in memory-m's 24 GiB
- Group B (0.5 CPU, 1 GiB) is small — fits wherever there's leftover space

Profile-aware packing consistently outperforms greedy round-robin.
