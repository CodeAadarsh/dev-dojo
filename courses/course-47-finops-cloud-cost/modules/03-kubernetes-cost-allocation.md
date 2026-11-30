# Kubernetes Cost Allocation

A platform team at a mid-size SaaS company received an EKS bill for $340,000 in a quarter. When engineering leadership asked which team had driven the growth, no one could answer. All workloads ran in a single cluster, on shared nodes, billed to a single AWS account. Finance could see the total; engineers could not explain it. That gap — between what the cloud provider charges and what each team actually caused — is the fundamental Kubernetes cost problem. The cloud bill reflects what the nodes cost. It says nothing about which pods are responsible.

Traditional cost allocation assumes a one-to-one mapping between resource and cost: one EC2 instance for one service. Kubernetes destroys that assumption by design. A node runs dozens of pods from multiple teams, and a pod's cost depends not just on its own resource use but on how well it neighbors with other pods on the same node.

---

## 1. Why Kubernetes Cost Is Hard

A cloud provider charges for nodes. Kubernetes runs pods. The allocation problem has three layers:

```
Cloud Bill                 K8s Cluster               Application Layer
──────────────             ───────────────────        ──────────────────
EC2: 10 × m5.xlarge        Node 1:                   team-a/api-server
     $0.200/hr each          pod: api-server          team-b/data-worker
     = $1,440/month          pod: data-worker         team-b/cache-warmer
                             pod: cache-warmer         kube-system/coredns
                             pod: coredns              ...overhead...
                           Node 2: ...
                           ...8 more nodes...

Question: What fraction of $1,440/month does team-a own?
```

No native Kubernetes API answers this question. The scheduler places pods without cost information. The kubelet reports resource usage, not cost. The node charges the same whether it runs one pod at 100% utilization or ten pods averaging 10% each.

The three obstacles to Kubernetes cost allocation:

**Shared infrastructure overhead.** Every node runs kube-system pods — CoreDNS, kube-proxy, the DaemonSets for logging and monitoring agents. These serve all teams but are attributable to none. A fair allocation model must decide how to split this overhead.

**Requests vs actual usage.** Kubernetes schedules based on `resources.requests`, not actual CPU/memory consumption. A pod requesting 2,000m CPU that only uses 400m occupies 2,000m of schedulable space on the node. The node's cost is driven by what is requested (which determines how many pods fit), not what is used.

**Idle capacity.** When a node is 40% utilized, the other 60% of that node's cost is idle — not attributable to any team. Who pays for it? The team that over-provisioned its requests? Split equally? Charged to a "platform overhead" bucket?

---

## 2. Requests vs Usage vs Limit

Every pod has three numbers that matter for cost:

```
resources:
  requests:
    cpu: "500m"      ← REQUESTS: what the scheduler reserves on the node
    memory: "256Mi"
  limits:
    cpu: "1000m"     ← LIMITS: the ceiling; CPU is throttled, memory OOMKilled
    memory: "512Mi"

Actual usage:
    cpu: ~180m       ← USAGE: what top/metrics-server reports at runtime
    memory: ~200Mi
```

**Requests determine cost.** The scheduler fits pods onto nodes based on requests. A node with 4,000m CPU and four pods each requesting 1,000m is "full" for scheduling purposes — even if actual usage is only 1,800m total. The node's cost is real; the reserved capacity is fictional.

**Limits determine behavior.** CPU limits throttle. Memory limits kill. Setting requests == limits (a "Guaranteed" QoS pod) prevents one noisy neighbor from starving another but locks capacity that may never be used.

**The over-request penalty:**
```
Node: 4 vCPU (4,000m) at $0.200/hr
Pod A requests: 1,000m, actually uses: 400m
Pod B requests: 1,000m, actually uses: 300m
Pod C requests: 1,000m, actually uses: 500m
Pod D requests: 1,000m, actually uses: 200m

Total requests: 4,000m (100% scheduled)
Total actual usage: 1,400m (35% utilized)
Idle-but-reserved: 2,600m = 65% of node cost paid for nothing

If requests were set to actual p99+20%:
  Pod A: 480m, Pod B: 360m, Pod C: 600m, Pod D: 240m = 1,680m total
  Scheduler could fit 2+ more pods per node → fewer nodes needed
```

The gap between requests and actual usage is the most direct lever on cluster cost.

---

## 3. Bin-Packing Efficiency

Bin-packing efficiency measures how well pod resource requests fill node capacity. High efficiency means more pods per node, fewer nodes, lower bill. Low efficiency means you are running 10 nodes to do the work of 6.

```
bin_packing_efficiency = Σ(pod_requests) / Σ(node_capacity)
```

This is calculated independently for CPU and memory — the lower of the two is the binding constraint.

**Worked example:**

```
Cluster: 10 × m5.xlarge nodes (4 vCPU, 16 GiB each)
  Total capacity: 40,000m CPU, 160 GiB memory

Pods (across all nodes):
  Total CPU requests: 18,000m
  Total memory requests: 110 GiB

CPU efficiency:  18,000 / 40,000 = 45%
Memory efficiency: 110 / 160    = 69%

CPU is the bottleneck at 45%.

Optimal nodes needed (memory-bound):
  Minimum by CPU: ceil(18,000 / 4,000) = 5 nodes
  Minimum by memory: ceil(110 / 16) = 7 nodes
  Memory-bound: 7 nodes needed

Running 10 nodes to fit 7 nodes' worth of work:
  Waste: 3 × $0.200/hr × 720 hr = $432/month

If requests were rightsized to p99+20%:
  Realistic CPU requests: ~12,000m
  Minimum nodes by CPU: ceil(12,000 / 4,000) = 3 nodes
  Memory still: 7 nodes (memory-bound)
  No change in this case — but in CPU-bound workloads, rightsizing is the unlock
```

**The packing coefficient** is the ratio of paid capacity to actually needed capacity:
```
packing_coefficient = nodes_running / nodes_minimum
Healthy range: 1.0–1.3 (0–30% headroom)
Warning: > 1.5 (50%+ waste)
```

---

## 4. Allocating Shared Cost

There are four common models for splitting cluster cost across teams when multiple teams share a cluster:

**1. Request-proportional allocation (default OpenCost model)**

Each namespace pays for the fraction of cluster resources it has requested:
```
team_cost = cluster_cost × (team_cpu_requests / cluster_cpu_requests)
         + cluster_cost × (team_mem_requests / cluster_mem_requests)
         / 2  (averaged across both dimensions)
```

Simple to implement. Fair in the sense that over-requesting teams pay more. Flaw: does not charge for idle capacity above requests.

**2. Usage-proportional allocation**

Same formula but using actual CPU/memory usage instead of requests. Incentivizes teams to lower usage. Problem: a team can "game" this by setting aggressive VPA downward pressure, starving itself to get a lower bill while degrading reliability.

**3. Namespace + overhead split**

Split cluster costs into: allocatable cost (attributed to namespace proportionally) and shared overhead cost (kube-system DaemonSets, etc., split equally per namespace or per team).

```
Allocatable cost = sum(node_hours × price) × efficiency_factor
Shared overhead = sum(node_hours × price) × (1 - efficiency_factor)

team_a_cost = (team_a_requests / total_requests) × allocatable_cost
            + (1 / num_teams) × shared_overhead
```

**4. Chargeback with idle tax**

Teams whose requests exceed their p99 usage by more than a threshold are charged an "idle tax" on the gap. This directly incentivizes rightsizing:
```
idle_m = max(0, cpu_requests - p99_cpu_usage)
idle_cost = idle_m / cluster_capacity × cluster_cost × idle_rate
```

If `idle_rate = 0.5` (50 cents on every dollar of wasted request), teams have a financial incentive to reduce over-provisioning rather than leaving it for the platform team to enforce.

---

## 5. The OpenCost / Kubecost Model

OpenCost is the CNCF-graduated open standard for Kubernetes cost allocation. Kubecost is its commercial implementation with a UI and policy engine. Both follow the same allocation model.

**What OpenCost allocates:**

```
Per-pod cost = cpu_cost + memory_cost + storage_cost + gpu_cost + network_cost

cpu_cost = cpu_request_core_hours × node_cpu_price_per_core_hour
         × max(1, cpu_usage / cpu_request)   ← if usage > request, charge the overage

memory_cost = memory_request_gib_hours × node_memory_price_per_gib_hour

Where:
  node_cpu_price_per_core_hour = node_hourly_price × cpu_ratio / node_cpu_capacity
  cpu_ratio = fraction of node price attributable to CPU (typically 0.4-0.6)
```

The "node price" comes from the cloud pricing API (AWS Pricing API, GCP Cloud Billing Catalog) queried by the OpenCost allocation engine. For spot or preemptible nodes, the spot price at the time of pod scheduling is used.

**OpenCost's idle cost handling:**

Idle cost = node cost not attributed to any pod. OpenCost can either:
- **Distribute idle cost** to namespaces proportionally (every team pays their share of wasted capacity)
- **Assign idle cost to a "cluster idle" bucket** (shows waste separately, not on any team)

The distribute model incentivizes teams to request less (they pay for cluster waste). The idle-bucket model gives transparency without punishing efficient teams for their neighbors' over-provisioning. FinOps-mature teams typically use the distribute model after teams understand the system; they start with the idle-bucket model to avoid confusion.

---

## 6. Idle vs Allocated vs Waste

The OpenCost/Kubecost cost triangle:

```
NODE COST
    │
    ├── ALLOCATED COST
    │     Pod requests that are "used" by some workload
    │     Fraction: cpu_requests / node_cpu_capacity
    │
    ├── IDLE COST
    │     Node capacity that is schedulable but no pod has requested
    │     Fraction: 1 - (sum_of_pod_requests / node_capacity)
    │     Caused by: over-provisioned nodes, imperfect bin-packing
    │
    └── WASTED COST (a subset of allocated)
          Resources requested but consistently not used
          Fraction: (pod_requests - p99_usage) / node_capacity
          Caused by: over-provisioned requests, legacy configurations
```

**Industry benchmarks (Kubecost 2024 State of K8s Cost report):**
- Average cluster efficiency (allocated / total): 68%
- Average request utilization (used / requested): 56%
- Combined: only 38% of provisioned cluster capacity delivers actual work

That means for a typical team: 62 cents of every cloud dollar pays for capacity that serves no request.

**A concrete team-level example:**

Team B runs `data-worker` with these characteristics:
```
Pod count: 8 replicas
cpu_request: 1,000m per pod → 8,000m total
p99 actual CPU: 320m per pod → 2,560m total
memory_request: 2 GiB per pod → 16 GiB total
p99 actual memory: 1.4 GiB per pod → 11.2 GiB total

Node share occupied: 8,000m / 32,000m cluster = 25%
If cluster costs $1,440/month:
  Allocated to team B: $360/month

Waste (request - p99+20% = 1,000m - 384m = 616m per pod):
  8 × 616m / 32,000m × $1,440 = $221.76/month of team B's budget is waste

Rightsizing request to 400m per pod:
  8 × 400m = 3,200m (vs 8,000m before)
  Team B now occupies 10% of cluster → $144/month
  Savings: $216/month
```

---

## 7. The Cost of Over-Requesting

Over-requesting is not a minor inefficiency — it is a cluster-wide tax that every team pays.

**The cascade effect:**
1. Team A sets `cpu: 2000m` on a pod that uses 400m.
2. The scheduler treats those 2,000m as occupied on whatever node the pod lands on.
3. Remaining schedulable capacity is 2,000m less per such pod.
4. When new pods arrive, the scheduler either fits them on a different node or triggers Cluster Autoscaler to add a new node.
5. That new node costs $0.200/hr, running 24/7 to satisfy a request ghost.

**The math on Challenge 02's scenario:**
48 replicas of `order-processor`, each requesting cpu: 1,000m but using ~270m p99 (the challenge's scenario). Nodes are m5.xlarge at 4 vCPUs.

```
Current state:
  Scheduler sees: 48 pods × 1,000m = 48,000m requested
  At 4,000m per node: needs 12 nodes minimum
  Actual cluster (with overhead): ~14 nodes

After rightsizing to p99+20% headroom = 270m + 54m = 324m:
  Scheduler sees: 48 pods × 324m = 15,552m requested
  At 4,000m per node: needs 4 nodes minimum
  Actual cluster (with overhead): ~5-6 nodes

Node reduction: 14 → 6 = 8 fewer nodes
Savings: 8 × $0.200/hr × 720 hr = $1,152/month
```

This is the financial case for rightsizing: it is not about saving one pod's cost — it is about reducing the number of nodes the cluster requires to schedule the entire fleet.

---

## Debugging

**How to find cost allocation problems in a live cluster:**

```bash
# 1. Find the namespace-level request vs actual usage gap (requires metrics-server)
kubectl top pods -A --sort-by=cpu 2>/dev/null | head -30

# Compare against configured requests:
kubectl get pods -A -o jsonpath='{range .items[*]}{.metadata.namespace}{"\t"}{.metadata.name}{"\t"}cpu_req={.spec.containers[0].resources.requests.cpu}{"\t"}mem_req={.spec.containers[0].resources.requests.memory}{"\n"}{end}' | head -20

# 2. Find the cluster-level idle CPU (approximate without Kubecost)
#    Sum all pod CPU requests across the cluster, compare to total node capacity
kubectl get nodes -o jsonpath='{range .items[*]}{.status.capacity.cpu}{"\n"}{end}' | paste -sd+ | bc
# → total cluster CPU cores (multiply by 1000 for millicores)

kubectl get pods -A -o jsonpath='{range .items[*]}{.spec.containers[0].resources.requests.cpu}{"\n"}{end}' | grep -v '^$' | python3 -c "
import sys
total = 0
for line in sys.stdin:
    v = line.strip()
    if v.endswith('m'): total += int(v[:-1])
    elif v: total += int(float(v) * 1000)
print(f'Total CPU requests: {total}m')
"

# 3. Find pods with zero resource requests (they consume capacity with no accounting)
kubectl get pods -A -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}: cpu={.spec.containers[0].resources.requests.cpu} mem={.spec.containers[0].resources.requests.memory}{"\n"}{end}' | grep 'cpu= '

# 4. Find namespaces without resource quotas (teams that can request unlimited capacity)
kubectl get resourcequota -A
kubectl get namespaces -o jsonpath='{range .items[*]}{.metadata.name}{"\n"}{end}' | while read ns; do
  kubectl get resourcequota -n $ns 2>/dev/null | grep -q . || echo "NO QUOTA: $ns"
done
```

**The three allocation audit questions:**
1. What is the ratio of `kubectl top pod` CPU usage to configured CPU requests across the fleet? Below 50% means significant over-requesting.
2. Which namespaces have no resource quotas? Those teams can request unlimited capacity and cause cluster autoscaling without accountability.
3. Is there a Kubecost or OpenCost deployment? If not, cost is invisible at the team level and FinOps cannot progress past "inform."

---

## Checkpoint

**1. Why can't you allocate Kubernetes costs directly from the cloud bill?**
The cloud bill reflects node charges. A node runs pods from multiple teams, services, and namespaces. There is no native Kubernetes API that records cost per pod. Cost allocation requires a layer (OpenCost/Kubecost) that maps pod scheduling decisions to node costs using the cloud pricing API.

**2. What is the difference between CPU requests, CPU limits, and actual CPU usage in the context of cost?**
CPU requests determine what the scheduler reserves on a node — this is the number that drives cost and bin-packing. CPU limits set a throttle ceiling at runtime. Actual CPU usage is what `kubectl top` reports. Only requests affect scheduling; usage determines efficiency. Over-requesting (high requests, low usage) locks capacity without delivering work.

**3. A cluster has 8 nodes, each 4 vCPU (32,000m total). Total pod CPU requests are 14,000m. What is the bin-packing efficiency? How many nodes are strictly necessary?**
Efficiency = 14,000 / 32,000 = 43.75%. Minimum nodes = ceil(14,000 / 4,000) = 4. The cluster is running 8 to do 4 nodes' worth of work — 50% idle.

**4. What is "idle cost" in the OpenCost model and why does it matter?**
Idle cost is node capacity that is schedulable (not consumed by any pod request) but still running and charging. It is the cost of over-provisioned nodes or imperfect bin-packing. It matters because it is the gap between what you pay and what you use — typically 30-60% of cluster cost in teams without active rightsizing.

**5. Team A requests 2,000m CPU per pod across 20 pods (40,000m total) but actual p99 usage is 500m per pod. The cluster uses m5.xlarge at $0.200/hr. How many extra nodes does the over-provisioning cause, and what does that cost per month?**
Actual nodes needed for rightsized requests: ceil(20 × 500m × 1.2 / 4,000m) = ceil(12,000 / 4,000) = 3 nodes.
Current nodes needed: ceil(40,000 / 4,000) = 10 nodes.
Extra nodes: 7. Monthly waste: 7 × $0.200 × 720 = $1,008/month.

**6. What is the difference between the "distribute idle" and "idle bucket" strategies in OpenCost?**
Distribute idle: idle cost is spread proportionally across all namespaces, so teams pay for their share of wasted cluster capacity. This incentivizes rightsizing but can confuse teams when their bill rises not because of their own usage but because a neighbor over-requested. Idle bucket: idle cost is tracked as a separate "cluster idle" line item, not charged to any team. Transparent but doesn't create financial incentive to rightsize.
