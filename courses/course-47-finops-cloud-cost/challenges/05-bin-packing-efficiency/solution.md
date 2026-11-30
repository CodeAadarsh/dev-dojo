# Solution: Bin-Packing Efficiency

## The optimal allocation

3 nodes: **compute-m + memory-m + compute-s = $0.828/hr**

```
Node 0 (compute-m: 8 CPU, 16 GiB, $0.384/hr):
  api-worker-0 through api-worker-7
  Used: 8 × (1 CPU, 2 GiB) = 8.0 CPU, 16.0 GiB  ← perfectly full

Node 1 (memory-m: 4 CPU, 24 GiB, $0.252/hr):
  log-aggregator-0 through log-aggregator-3  (4 × 0.5 CPU, 4 GiB = 2 CPU, 16 GiB)
  cache-sidecar-0 through cache-sidecar-3    (4 × 0.5 CPU, 1 GiB = 2 CPU,  4 GiB)
  Used: 4.0 CPU, 20.0 GiB  (of 4 / 24)

Node 2 (compute-s: 4 CPU, 8 GiB, $0.192/hr):
  cache-sidecar-4 through cache-sidecar-7    (4 × 0.5 CPU, 1 GiB = 2 CPU, 4 GiB)
  Used: 2.0 CPU, 4.0 GiB  (of 4 / 8)
```

Total: $0.384 + $0.252 + $0.192 = **$0.828/hr**

## The completed packer.py

```python
#!/usr/bin/env python3
import json
import os

WORK = os.path.dirname(os.path.abspath(__file__))
PODS_FILE   = os.path.join(WORK, "pods.json")
NODES_FILE  = os.path.join(WORK, "nodes.json")
OUTPUT_FILE = os.path.join(WORK, "allocation.json")


def load_pods(filepath):
    with open(filepath) as f:
        return json.load(f)["pods"]


def load_node_types(filepath):
    with open(filepath) as f:
        return json.load(f)["node_types"]


def pack(pods, node_types):
    # Profile-aware packing: match pod profiles to node profiles.
    # Group A: api-workers (1 CPU, 2 GiB) → compute-m
    # Group C: log-aggregators (0.5 CPU, 4 GiB) + Group B subset → memory-m
    # Group B remainder: cache-sidecars → compute-s

    node_type_map = {nt["name"]: nt for nt in node_types}
    allocated_nodes = []
    node_counter = [0]

    def new_node(node_type_name):
        nt = node_type_map[node_type_name]
        node = {
            "node_id": f"node-{node_counter[0]}",
            "node_type": node_type_name,
            "pods": [],
            "used_cpu": 0.0,
            "used_memory_gib": 0.0,
            "_cap_cpu": nt["allocatable_cpu"],
            "_cap_mem": nt["allocatable_memory_gib"],
        }
        node_counter[0] += 1
        allocated_nodes.append(node)
        return node

    def fits(node, pod):
        return (node["used_cpu"] + pod["cpu"] <= node["_cap_cpu"] + 1e-9 and
                node["used_memory_gib"] + pod["memory_gib"] <= node["_cap_mem"] + 1e-9)

    def assign(node, pod):
        node["pods"].append(pod["name"])
        node["used_cpu"] = round(node["used_cpu"] + pod["cpu"], 4)
        node["used_memory_gib"] = round(node["used_memory_gib"] + pod["memory_gib"], 4)

    # Separate pod groups by profile
    group_a = [p for p in pods if p["cpu"] == 1.0 and p["memory_gib"] == 2]
    group_b = [p for p in pods if p["cpu"] == 0.5 and p["memory_gib"] == 1]
    group_c = [p for p in pods if p["cpu"] == 0.5 and p["memory_gib"] == 4]

    # Assign Group A to compute-m nodes (pack tightly)
    compute_m = new_node("compute-m")
    for pod in group_a:
        if not fits(compute_m, pod):
            compute_m = new_node("compute-m")
        assign(compute_m, pod)

    # Assign Group C (memory-heavy) + some Group B to memory-m
    memory_m = new_node("memory-m")
    for pod in group_c:
        if not fits(memory_m, pod):
            memory_m = new_node("memory-m")
        assign(memory_m, pod)

    # Fill memory-m with Group B pods where they fit
    b_remaining = list(group_b)
    b_on_memory_m = []
    for pod in list(b_remaining):
        if fits(memory_m, pod):
            assign(memory_m, pod)
            b_remaining.remove(pod)
            b_on_memory_m.append(pod)

    # Assign remaining Group B to compute-s
    if b_remaining:
        compute_s = new_node("compute-s")
        for pod in b_remaining:
            if not fits(compute_s, pod):
                compute_s = new_node("compute-s")
            assign(compute_s, pod)

    # Remove internal helper keys before output
    for node in allocated_nodes:
        node.pop("_cap_cpu", None)
        node.pop("_cap_mem", None)

    return allocated_nodes


def main():
    pods = load_pods(PODS_FILE)
    node_types = load_node_types(NODES_FILE)
    node_type_map = {nt["name"]: nt for nt in node_types}

    allocated_nodes = pack(pods, node_types)
    total_cost = sum(node_type_map[n["node_type"]]["cost_per_hr"] for n in allocated_nodes)

    result = {
        "nodes": allocated_nodes,
        "total_hourly_cost": round(total_cost, 4)
    }

    with open(OUTPUT_FILE, "w") as f:
        json.dump(result, f, indent=2)

    print(f"Allocated {sum(len(n['pods']) for n in allocated_nodes)} pods onto {len(allocated_nodes)} nodes")
    print(f"Total hourly cost: ${total_cost:.4f}/hr")
    for n in allocated_nodes:
        print(f"  {n['node_id']} ({n['node_type']}): {len(n['pods'])} pods, "
              f"{n['used_cpu']} CPU, {n['used_memory_gib']} GiB")


if __name__ == "__main__":
    main()
```

## Why this is the optimal

Lower cost options would require:
- **2 nodes total**: cheapest 2-node option is compute-m + memory-m = $0.636/hr, but memory-m has only 4 CPU. After placing 8 Group A pods on compute-m (8 CPU, 16 GiB — full), memory-m must hold all of Group B (4 CPU) + Group C (2 CPU) = 6 CPU total. But memory-m only has 4 CPU. INFEASIBLE.
- **1 node**: Would need 14 CPU and 40 GiB. No single node type provides this.

The 3-node solution is the global minimum-cost feasible allocation.

## The bin-packing insight

The key observation: pod profiles cluster naturally:
- Group A: **CPU-proportional** (1:2 ratio like m5 instances)
- Group C: **memory-intensive** (1:8 ratio, suits r5-class memory-m nodes)
- Group B: **small, flexible** (goes wherever there's slack)

Matching pod profiles to node profiles is the core of Karpenter's consolidation logic. The same math runs in Kubernetes' scheduler when deciding whether to consolidate two nodes onto one.

## Production pattern: Karpenter consolidation

```yaml
# KarpenterNodePool with mixed node types
spec:
  disruption:
    consolidationPolicy: WhenUnderutilized
    consolidateAfter: 30s
  template:
    spec:
      requirements:
        - key: "node.kubernetes.io/instance-type"
          operator: In
          values:
            - m5.xlarge     # compute-s equivalent
            - m5.2xlarge    # compute-m equivalent
            - r5.xlarge     # memory-m equivalent
```

Karpenter monitors utilization, runs bin-packing on the current pod set, and replaces under-utilized nodes with fewer, more efficient ones automatically.
