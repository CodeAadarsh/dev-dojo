#!/usr/bin/env bash
# Plants pods.json, nodes.json, starter packer.py, checker.py for "Bin-Packing Efficiency".
# packer.py is preserved on re-run.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/05-bin-packing-efficiency"
mkdir -p "$WORK"

# ── pods.json ─────────────────────────────────────────────────────────────────
# 20 pods total:
#   Group A: 8 pods × (1 CPU, 2 GiB)   → 8 CPU,  16 GiB
#   Group B: 8 pods × (0.5 CPU, 1 GiB) → 4 CPU,   8 GiB
#   Group C: 4 pods × (0.5 CPU, 4 GiB) → 2 CPU,  16 GiB
#   Total:                               14 CPU,  40 GiB
cat > "$WORK/pods.json" << 'JSONEOF'
{
  "pods": [
    {"name": "api-worker-0",    "cpu": 1.0, "memory_gib": 2},
    {"name": "api-worker-1",    "cpu": 1.0, "memory_gib": 2},
    {"name": "api-worker-2",    "cpu": 1.0, "memory_gib": 2},
    {"name": "api-worker-3",    "cpu": 1.0, "memory_gib": 2},
    {"name": "api-worker-4",    "cpu": 1.0, "memory_gib": 2},
    {"name": "api-worker-5",    "cpu": 1.0, "memory_gib": 2},
    {"name": "api-worker-6",    "cpu": 1.0, "memory_gib": 2},
    {"name": "api-worker-7",    "cpu": 1.0, "memory_gib": 2},
    {"name": "cache-sidecar-0", "cpu": 0.5, "memory_gib": 1},
    {"name": "cache-sidecar-1", "cpu": 0.5, "memory_gib": 1},
    {"name": "cache-sidecar-2", "cpu": 0.5, "memory_gib": 1},
    {"name": "cache-sidecar-3", "cpu": 0.5, "memory_gib": 1},
    {"name": "cache-sidecar-4", "cpu": 0.5, "memory_gib": 1},
    {"name": "cache-sidecar-5", "cpu": 0.5, "memory_gib": 1},
    {"name": "cache-sidecar-6", "cpu": 0.5, "memory_gib": 1},
    {"name": "cache-sidecar-7", "cpu": 0.5, "memory_gib": 1},
    {"name": "log-aggregator-0","cpu": 0.5, "memory_gib": 4},
    {"name": "log-aggregator-1","cpu": 0.5, "memory_gib": 4},
    {"name": "log-aggregator-2","cpu": 0.5, "memory_gib": 4},
    {"name": "log-aggregator-3","cpu": 0.5, "memory_gib": 4}
  ],
  "note": "All values are requests (allocatable units). No K8s overhead to subtract — the allocatable values in nodes.json already account for it."
}
JSONEOF

# ── nodes.json ────────────────────────────────────────────────────────────────
# Node types (allocatable already includes K8s overhead deduction):
#   compute-s: 4 CPU,  8 GiB,  $0.192/hr  (like m5.xlarge, allocatable)
#   compute-m: 8 CPU, 16 GiB,  $0.384/hr  (like m5.2xlarge, allocatable)
#   memory-m:  4 CPU, 24 GiB,  $0.252/hr  (like r5.xlarge, allocatable)
#
# Reference optimal: 1 compute-m + 1 compute-s + 1 memory-m = $0.828/hr
# Feasibility verified:
#   compute-m (8 CPU, 16 GiB): all 8 api-workers (8 CPU, 16 GiB) — perfectly full
#   memory-m  (4 CPU, 24 GiB): 4 log-aggregators (2 CPU, 16 GiB) + 4 cache-sidecars (2 CPU, 4 GiB) = 4 CPU, 20 GiB ✓
#   compute-s (4 CPU,  8 GiB): 4 cache-sidecars (2 CPU, 4 GiB) ✓
cat > "$WORK/nodes.json" << 'JSONEOF'
{
  "node_types": [
    {
      "name": "compute-s",
      "allocatable_cpu": 4.0,
      "allocatable_memory_gib": 8.0,
      "cost_per_hr": 0.192,
      "description": "m5.xlarge equivalent (allocatable after K8s overhead)"
    },
    {
      "name": "compute-m",
      "allocatable_cpu": 8.0,
      "allocatable_memory_gib": 16.0,
      "cost_per_hr": 0.384,
      "description": "m5.2xlarge equivalent (allocatable after K8s overhead)"
    },
    {
      "name": "memory-m",
      "allocatable_cpu": 4.0,
      "allocatable_memory_gib": 24.0,
      "cost_per_hr": 0.252,
      "description": "r5.xlarge equivalent — high memory, allocatable after K8s overhead"
    }
  ],
  "note": "allocatable values already deduct K8s system overhead. Pods must fit within these limits."
}
JSONEOF

# ── starter packer.py (preserved on re-run) ───────────────────────────────────
if [ ! -f "$WORK/packer.py" ]; then
cat > "$WORK/packer.py" << 'PYEOF'
#!/usr/bin/env python3
"""
packer.py — allocate pods to nodes to minimize total hourly cost.

Usage:
    cd ~/.kube-dojo-work/course-47/05-bin-packing-efficiency
    python3 packer.py
    cat allocation.json

Then verify:
    bash courses/course-47-finops-cloud-cost/challenges/05-bin-packing-efficiency/verify.sh

Output format (allocation.json):
    {
      "nodes": [
        {
          "node_id": "node-0",
          "node_type": "compute-m",
          "pods": ["api-worker-0", "api-worker-1", ...],
          "used_cpu": 8.0,
          "used_memory_gib": 16.0
        }
      ],
      "total_hourly_cost": 0.828
    }
"""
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
    """
    Assign each pod to a node. Return a list of node dicts with pod assignments.

    Approach ideas:
    1. First-Fit Decreasing (FFD): sort pods by CPU desc, greedily assign to first fitting node.
       Open new nodes as needed, choosing the cheapest type that can fit the pod.
    2. Manual optimal: for 20 pods and 3 node types, the optimal can be found by inspection
       (see brief.md for the breakdown).

    The verifier checks:
      - all 20 pods are scheduled
      - no node is overloaded (used_cpu <= allocatable_cpu, used_memory <= allocatable_memory)
      - total_hourly_cost <= 0.952  (reference optimal $0.828 × 1.15)
    """
    raise NotImplementedError(
        "Implement pack():\n"
        "1. For each pod, find a node that fits (or open a new node)\n"
        "2. Choose node types to minimize total hourly cost\n"
        "3. Return list of node dicts with 'node_id', 'node_type', 'pods', 'used_cpu', 'used_memory_gib'"
    )


def main():
    pods = load_pods(PODS_FILE)
    node_types = load_node_types(NODES_FILE)

    # Build a dict for quick node type lookup
    node_type_map = {nt["name"]: nt for nt in node_types}

    allocated_nodes = pack(pods, node_types)

    total_cost = sum(
        node_type_map[n["node_type"]]["cost_per_hr"]
        for n in allocated_nodes
    )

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
PYEOF
fi

# ── checker.py (always refreshed) ────────────────────────────────────────────
cat > "$WORK/checker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
checker.py — validates allocation.json from packer.py.

Reference optimal:
  3 nodes: 1 compute-m ($0.384) + 1 memory-m ($0.252) + 1 compute-s ($0.192) = $0.828/hr

  Node layout:
    compute-m: api-worker-0..7       (8 CPU,  16 GiB — perfectly filled)
    memory-m:  log-aggregator-0..3   (2 CPU,  16 GiB)
               cache-sidecar-0..3    (2 CPU,   4 GiB)
               total: 4 CPU, 20 GiB (of 24 available)
    compute-s: cache-sidecar-4..7   (2 CPU,   4 GiB)

  Acceptable cost threshold: $0.828 × 1.15 = $0.952/hr
"""
import json
import os
import sys

WORK = os.path.dirname(os.path.abspath(__file__))
PODS_FILE   = os.path.join(WORK, "pods.json")
NODES_FILE  = os.path.join(WORK, "nodes.json")
OUTPUT_FILE = os.path.join(WORK, "allocation.json")

OPTIMAL_COST = 0.828
COST_THRESHOLD = OPTIMAL_COST * 1.15  # $0.952/hr

def fail(msg):
    print(f"  FAIL  {msg}")
    return False

def ok(msg):
    print(f"  ok    {msg}")
    return True

try:
    with open(PODS_FILE) as f:
        pods_data = json.load(f)["pods"]
    with open(NODES_FILE) as f:
        node_types = {nt["name"]: nt for nt in json.load(f)["node_types"]}
    with open(OUTPUT_FILE) as f:
        alloc = json.load(f)
except FileNotFoundError as e:
    print(f"File not found: {e}")
    sys.exit(1)
except json.JSONDecodeError as e:
    print(f"JSON parse error: {e}")
    sys.exit(1)

pods_map = {p["name"]: p for p in pods_data}
all_pod_names = set(pods_map.keys())

results = []
allocated_pods = set()

# Check each node
for node in alloc.get("nodes", []):
    ntype = node.get("node_type")
    if ntype not in node_types:
        results.append(fail(f"Unknown node_type '{ntype}'"))
        continue

    cap_cpu = node_types[ntype]["allocatable_cpu"]
    cap_mem = node_types[ntype]["allocatable_memory_gib"]

    used_cpu = sum(pods_map[p]["cpu"] for p in node.get("pods", []) if p in pods_map)
    used_mem = sum(pods_map[p]["memory_gib"] for p in node.get("pods", []) if p in pods_map)

    if used_cpu > cap_cpu + 0.001:
        results.append(fail(f"{node.get('node_id')} CPU overloaded: {used_cpu} > {cap_cpu}"))
    if used_mem > cap_mem + 0.001:
        results.append(fail(f"{node.get('node_id')} Memory overloaded: {used_mem} > {cap_mem}"))

    allocated_pods.update(node.get("pods", []))

# Check all pods scheduled
unscheduled = all_pod_names - allocated_pods
extra = allocated_pods - all_pod_names
if unscheduled:
    results.append(fail(f"{len(unscheduled)} pods not scheduled: {sorted(unscheduled)[:5]}"))
else:
    results.append(ok(f"All {len(all_pod_names)} pods scheduled"))

if extra:
    results.append(fail(f"Unknown pod names in allocation: {sorted(extra)[:5]}"))

# Check cost
total_cost = alloc.get("total_hourly_cost", 0)
if total_cost <= COST_THRESHOLD:
    results.append(ok(f"total_hourly_cost: ${total_cost:.4f}/hr  (threshold: ${COST_THRESHOLD:.4f}/hr, optimal: ${OPTIMAL_COST:.3f}/hr)"))
else:
    results.append(fail(f"total_hourly_cost: ${total_cost:.4f}/hr  (threshold: ${COST_THRESHOLD:.4f}/hr — try fewer/smaller nodes)"))

if all(results):
    print(f"\nAll checks passed. Run verify.sh to get the flag.")
    sys.exit(0)
else:
    print("\nSome checks failed. Re-read brief.md and check your allocation.")
    sys.exit(1)
PYEOF

echo
echo "Work directory : $WORK"
echo "Files:"
echo "  pods.json     — 20 pods with CPU/memory requests"
echo "  nodes.json    — 3 node types with allocatable capacity and hourly cost"
echo "  packer.py     — YOUR allocator to implement"
echo "  checker.py    — validates allocation.json"
echo
echo "Quick start:"
echo "  cd $WORK"
echo "  python3 -c \"import json; p=json.load(open('pods.json'))['pods']; print('Total CPU:', sum(x['cpu'] for x in p), 'Total Mem GiB:', sum(x['memory_gib'] for x in p))\""
echo "  # Implement packer.py, then:"
echo "  python3 packer.py && python3 checker.py"
