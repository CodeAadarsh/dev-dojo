# Rightsizing and Autoscaling Economics

In 2017, Pinterest's infrastructure team ran a cluster efficiency audit and found that their average CPU utilization was 10-15% — they were paying for nine idle cores for every one that did real work. After 18 months of systematic rightsizing, VPA deployment, and bin-packing improvements, they had eliminated hundreds of servers' worth of waste. The scale of savings, later cited at over $100M, came not from one dramatic change but from applying the same loop — measure, compute p99 + headroom, adjust, repeat — across thousands of workloads. The lesson is that rightsizing is not a one-time audit. It is an engineering process.

This module covers the full lifecycle: how to compute defensible recommendations, how VPA, HPA, and Karpenter automate different parts of the loop, and the economics of each autoscaling mechanism so you can choose the right tool for each workload.

---

## 1. The Rightsizing Loop

The core algorithm for rightsizing a pod's CPU request is:

```
recommendation = p99(cpu_usage, lookback_window) × (1 + headroom_ratio)
```

Where `headroom_ratio` is typically 0.15–0.25 (15–25% above p99). This ensures the pod can absorb burst traffic above its recent p99 without being throttled, while not requesting 3× what it needs.

**Why p99, not peak:**

```
CPU usage over 7 days (pod: order-processor, illustrative):
  p50 (median):    180m
  p90:             280m
  p99:             340m
  p99.9:           890m
  Peak (max):    1,200m

If you provision to peak: 1,200m requested
If you provision to p99+20%: 340m × 1.20 = 408m requested

Difference: 792m per pod. At 48 pods on m5.xlarge ($0.200/hr):
  Current (peak-provisioned): 48 × 1,200m = 57,600m → 15 nodes minimum
  Rightsized (p99+20%):       48 × 408m   = 19,584m → 5 nodes minimum
  Node delta: 10 nodes × $0.200 × 720hr = $1,440/month savings
```

The p99.9 and peak exist for a reason — they represent real moments of load. But provisioning every pod for the worst 0.1% of traffic means every pod is wasteful 99.9% of the time. The correct response to genuine p99.9 load is autoscaling (HPA), not over-provisioning every replica.

**Lookback window selection:**

| Workload type          | Recommended lookback | Reason |
|------------------------|---------------------|--------|
| Stateless API service  | 7–14 days           | Captures weekly traffic cycles |
| Batch job              | Last 10 runs        | Captures job variance |
| Seasonal workload      | 30–90 days          | Captures monthly peaks |
| New service (<30 days) | Monitor only        | No recommendation until baseline |

A 1-day lookback is almost always wrong: it may catch either an unusually quiet day or an incident replay. A 90-day lookback is too conservative for services that have recently changed behavior (new feature, refactor).

---

## 2. Vertical Pod Autoscaler (VPA)

VPA observes a pod's CPU and memory usage over time and recommends (or automatically applies) new request and limit values. It operates in three modes:

```
mode: "Off"       → compute recommendations only, no changes applied
mode: "Initial"   → apply recommendations only at pod creation, never evict
mode: "Auto"      → apply recommendations at any time, may evict + restart pods
```

**When VPA is appropriate:**

VPA works well for workloads where the resource profile is stable and restart-on-resize is acceptable:
- Background workers, batch jobs, ML training pods
- Stateful services with graceful shutdown (databases in development environments)
- Services with multiple replicas where VPA can evict one at a time

**When VPA causes problems:**

VPA in "Auto" mode restarts pods to apply new requests. For:
- Single-replica deployments: VPA "Auto" mode causes downtime
- Services with long startup times: frequent VPA restarts degrade availability
- Services already using HPA: VPA and HPA conflict if both are adjusting CPU (VPA changes the denominator for HPA's utilization calculation)

The safe deployment pattern:

```yaml
apiVersion: autoscaling.k8s.io/v1
kind: VerticalPodAutoscaler
metadata:
  name: order-processor-vpa
spec:
  targetRef:
    apiVersion: apps/v1
    kind: Deployment
    name: order-processor
  updatePolicy:
    updateMode: "Off"        # recommendations only; apply via GitOps
  resourcePolicy:
    containerPolicies:
      - containerName: app
        minAllowed:
          cpu: "100m"        # floor: don't recommend below 100m
          memory: "128Mi"
        maxAllowed:
          cpu: "2000m"       # ceiling: don't exceed 2 vCPU
          memory: "2Gi"
        controlledResources:
          - cpu
          - memory
```

Read VPA recommendations with:
```bash
kubectl get vpa order-processor-vpa -o jsonpath='{.status.recommendation.containerRecommendations[0]}'
```

The recommendation object contains `lowerBound`, `target`, and `upperBound`. Use `target` for requests and `upperBound` for limits.

**VPA economics:**

A team that runs VPA in "Off" mode on all production deployments and reviews the recommendations monthly typically reduces CPU requests by 30-50% over 90 days (based on Kubecost's customer data). At scale:

```
Fleet: 200 deployments, average 5 replicas, average savings 500m CPU/pod
  200 × 5 × 500m = 500,000m = 500 vCPUs freed
  At 4 vCPU per m5.xlarge: 125 fewer nodes
  At $0.200/hr × 720hr: $18,000/month savings
```

---

## 3. HPA Economics: Horizontal Scaling Cost Tradeoffs

The Horizontal Pod Autoscaler (HPA) scales replica count based on a metric, typically CPU utilization or a custom metric. The economics of HPA are about two costs: the cost of under-scaling (latency degradation, errors) and the cost of over-scaling (idle replicas).

**HPA target utilization is a cost parameter:**

```yaml
spec:
  metrics:
  - type: Resource
    resource:
      name: cpu
      target:
        type: Utilization
        averageUtilization: 70    # scale up when avg CPU > 70% of requests
```

If `averageUtilization: 70`, HPA maintains 30% headroom. At steady state:
- Pods run at 70% of their CPU request
- 30% CPU headroom remains for bursts
- Number of replicas = ceil(measured_utilization / 0.70)

The tradeoff: lower target = more headroom = more replicas = higher cost. Higher target = less headroom = fewer replicas = higher risk of CPU throttling before scale-out completes.

**Scale-out lag cost:**

HPA scale-out takes time: typically 30-90 seconds from metric breach to pod Running. During this window, existing pods absorb the load. If pods are CPU-throttled during scale-out, users experience latency spikes. The FinOps-informed question: is it cheaper to maintain an extra replica at all times (the cost of always-on headroom) or to accept occasional scale-out lag?

```
Extra replica cost: $0.200/hr × 1/4 node share × 720hr = $36/month
Scale-out latency cost: incident rate × latency SLO breach penalty

If the service has a 99.9% SLO and scale-out breaches it:
  Monthly incident budget: 0.1% × 43,200 min = 43.2 min
  One scale-out event lasts ~90 sec = 1.5 min
  You can afford 28 scale-out events before breaching SLO

If traffic spikes happen daily: 30/month > 28 → maintain extra replica
Cost: $36/month vs SLO breach risk → easy ROI
```

---

## 4. Cluster Autoscaler and Karpenter

Cluster Autoscaler (CA) adds or removes nodes based on pending pods and node utilization. Karpenter is AWS's newer node provisioner that makes the same decisions with better bin-packing and faster scale-out.

**Cluster Autoscaler behavior:**

```
Scale-up trigger: unschedulable pod (no node has enough capacity for the pod's requests)
Scale-down trigger: node utilization < 50% (configurable) for 10+ minutes
Scale-down delay: 10 minutes (--scale-down-unneeded-time), prevents thrashing
```

CA scale-up latency: 2-5 minutes (node provisioning + join + pod scheduling). This is the reason over-provisioning exists — teams pad requests to avoid being unschedulable.

**Karpenter's advantages over CA:**

```
CA:
  - Requires pre-defined node groups (Auto Scaling Groups)
  - Scales based on pending pod count
  - New node type requires new ASG configuration
  - Scale-up: 2-5 min

Karpenter:
  - Directly calls EC2 RunInstances API (no ASG layer)
  - Selects instance type to fit pending pods (bin-packing-aware)
  - Can choose from dozens of instance types in one NodePool
  - Scale-up: 60-90 seconds
  - Consolidation: continuously checks whether pods can be moved
    to fewer nodes → drains and terminates under-utilized nodes
```

**Karpenter consolidation economics:**

Karpenter's consolidation loop runs continuously. When it detects that a node's workloads can be moved to other nodes without exceeding their capacity, it drains and terminates the node. This is CA's scale-down but more aggressive and faster.

```
Consolidation example:
  Node A: 2 pods using 1,200m CPU total on a 4,000m node (30% utilized)
  Node B: 3 pods using 2,500m CPU total on a 4,000m node (62% utilized)
  Node C: 1 pod using 800m CPU total on a 4,000m node (20% utilized)

  Total used: 4,500m across 12,000m capacity (37.5% efficiency)

  Karpenter consolidation:
    Move Node C's pod to Node A: 1,200 + 800 = 2,000m (50% utilized) → fits
    Drain Node C, terminate it
    
  After consolidation: 2 nodes, 4,500m across 8,000m capacity (56% efficiency)
  Savings: 1 node × $0.200 × 720hr = $144/month per consolidation cycle

```

The financial value of Karpenter over CA is primarily in consolidation: CA will not remove a node unless utilization drops below its threshold AND the node has been underutilized for the configured duration. Karpenter re-evaluates continuously and bins more aggressively.

---

## 5. Scale-to-Zero Economics

Scale-to-zero means reducing a deployment's replica count to zero when there is no traffic. This eliminates 100% of compute cost for idle periods, at the cost of a cold-start latency penalty when the first request arrives.

**The economics are compelling for intermittent workloads:**

```
Dev/staging environment: runs 8 hours/day, 5 days/week
  On-demand (always running): $0.200/hr × 24 × 30 = $144/month per m5.xlarge node
  Scale-to-zero (8h × 22 days): $0.200 × 176 hr/month = $35.20/month per node
  Savings: $108.80/month per node = 75.6%

Monthly savings for a 5-node staging cluster:
  5 × $108.80 = $544/month = $6,528/year
```

**KEDA for event-driven scale-to-zero:**

KEDA (Kubernetes Event-driven Autoscaling) extends HPA to scale deployments based on queue depth, Kafka consumer lag, or custom metrics — including scaling to zero when the queue is empty:

```yaml
apiVersion: keda.sh/v1alpha1
kind: ScaledObject
metadata:
  name: image-resize-consumer
spec:
  scaleTargetRef:
    name: image-resize
  minReplicaCount: 0           # scale to zero when queue is empty
  maxReplicaCount: 50
  cooldownPeriod: 300          # wait 5 minutes before scaling down to zero
  triggers:
  - type: aws-sqs-queue
    metadata:
      queueURL: https://sqs.us-east-1.amazonaws.com/123456789/image-jobs
      queueLength: "5"         # 1 replica per 5 messages in queue
```

For the `image-resize` workload from Challenge 03 (a stateless queue consumer), scale-to-zero is natural: when no images are queued, no instances should run. KEDA makes this automatic.

**Cold-start penalty assessment:**

Scale-to-zero has a cold-start cost. For containerized services:
```
Time to first pod ready = image pull time (0-30s, cached image: ~0s) 
                        + container startup time (1-30s)
                        + readiness probe passing delay (varies)
Total typical cold-start: 30-90 seconds

Acceptable for: batch jobs, async workers, dev environments, low-traffic APIs
Unacceptable for: p99-latency-sensitive user-facing services
```

---

## 6. Bin-Packing Math

Bin-packing is the allocation of pods to nodes to minimize total node cost. It is an NP-hard problem in the general case, but greedy heuristics (First Fit Decreasing) achieve near-optimal results for typical Kubernetes pod profiles.

**The two-dimensional bin-packing problem:**

Each pod has two requests (CPU and memory), and each node has two capacities. A valid packing must satisfy both dimensions simultaneously.

```
Node types (illustrative, AWS, 2025 prices):
  small:   2 vCPU,  4 GiB, $0.045/hr
  medium:  4 vCPU,  8 GiB, $0.090/hr
  large:   8 vCPU, 16 GiB, $0.170/hr

Pod fleet (from Challenge 05 profile):
  Group A: 8 pods × (1.0 CPU, 2.0 GiB) = 8.0 CPU total, 16 GiB total
  Group B: 8 pods × (0.5 CPU, 1.0 GiB) = 4.0 CPU total,  8 GiB total
  Group C: 4 pods × (0.5 CPU, 4.0 GiB) = 2.0 CPU total, 16 GiB total
  ──────────────────────────────────────────────────────────────────────
  Total:                                 14.0 CPU,        40 GiB
```

**Naive packing (1 pod per medium node):**
```
20 pods × 1 medium node = 20 nodes × $0.090/hr = $1.80/hr
Efficiency: 14.0 CPU / (20 × 4 CPU) = 17.5% CPU utilization
           40 GiB / (20 × 8 GiB)   = 25.0% memory utilization
```

**First Fit Decreasing on memory (memory is binding for Group C):**

Sort pods by memory descending: Group C pods (4 GiB each) first, then Group A (2 GiB), then Group B (1 GiB).

Pack Group C (4 × 0.5 CPU, 4.0 GiB) onto large nodes:
- Large node 1: pod C1 (0.5 CPU, 4 GiB), pod C2 (0.5 CPU, 4 GiB), pod C3 (0.5 CPU, 4 GiB), pod C4 (0.5 CPU, 4 GiB) → 2.0 CPU used, 16 GiB used → full on memory
- 1 large node used: $0.170/hr

Pack Group A (8 × 1.0 CPU, 2.0 GiB) onto medium nodes:
- Medium node 1: pod A1 (1 CPU, 2 GiB), pod A2 (1 CPU, 2 GiB), pod A3 (1 CPU, 2 GiB), pod A4 (1 CPU, 2 GiB) → 4 CPU, 8 GiB → full on both
- Medium node 2: pod A5–A8 same → 4 CPU, 8 GiB → full
- 2 medium nodes: 2 × $0.090 = $0.180/hr

Pack Group B (8 × 0.5 CPU, 1.0 GiB) onto medium nodes or remaining space:
- Medium node 3: 8 × (0.5 CPU, 1 GiB) → 4 CPU, 8 GiB → fits exactly on 1 medium node
- 1 medium node: $0.090/hr

**Optimal packing cost:**
```
1 large + 3 medium = $0.170 + 3 × $0.090 = $0.170 + $0.270 = $0.440/hr

vs naive: $1.80/hr

Savings: ($1.80 - $0.440) / $1.80 = 75.6%
Monthly savings: ($1.80 - $0.440) × 720 = $979.20/month
```

The key insight: mixing node types (large nodes for memory-heavy pods, medium for balanced) achieves better bin-packing than uniform fleets. Karpenter automates this by selecting the cheapest instance type that fits each batch of pending pods.

---

## Debugging

**How to audit rightsizing and autoscaling opportunities:**

```bash
# 1. Find pods with the largest gap between CPU request and actual p50 usage
# Requires metrics-server
kubectl top pods -A | sort -k3 -rn | head -20
# Compare to requests:
kubectl get pods -A -o jsonpath='{range .items[*]}{.metadata.namespace}{"\t"}{.metadata.name}{"\t"}{.spec.containers[0].resources.requests.cpu}{"\n"}{end}' | head -20

# 2. Check if VPA is installed and what it recommends
kubectl get vpa -A
kubectl describe vpa <name> -n <namespace>
# Look for: status.recommendation.containerRecommendations[0].target

# 3. Find HPA objects and their current scale state
kubectl get hpa -A
# TARGETS column shows: current%/target% for CPU-based HPA
# If TARGETS = 5%/70%, the deployment is massively over-provisioned at steady state

# 4. Check cluster autoscaler log for scale events (AWS EKS)
kubectl logs -n kube-system -l app=cluster-autoscaler --tail=100 | grep -E "scale (up|down)|unschedulable"

# 5. Find pods that are CPU-throttled (high cpu_throttled_seconds indicates over-tight limits)
# With Prometheus:
# rate(container_cpu_cfs_throttled_seconds_total[5m]) > 0.1
# In kubectl (less precise):
kubectl top pods -A | awk '$3 ~ /[0-9]/ {if ($3+0 > 900) print "HIGH CPU:", $0}'
```

**Three rightsizing red flags:**
1. HPA min replicas == HPA max replicas: autoscaling is configured but disabled. This is common after incidents when teams set min=max as a "safety measure" and forget to revert.
2. CPU request >> CPU limit on pods without HPA: the pod can never burst past its request even if it needs to. This is usually a copy-paste from a resource-constrained environment.
3. VPA installed but `updateMode: "Off"` and no process to review recommendations: VPA is generating data that no one reads.

---

## Checkpoint

**1. What is the rightsizing formula and why is p99 chosen over peak?**
`recommendation = p99(cpu_usage, lookback) × (1 + headroom_ratio)`. p99 is chosen because peak usage is a rare event (by definition, >99% of samples are below p99). Provisioning every replica for the peak means 99%+ of the time those resources are idle. The correct response to genuine peak load is HPA (add replicas), not over-provisioning every existing replica.

**2. What is the VPA "Off" mode use case and why is "Auto" mode dangerous for single-replica deployments?**
"Off" mode generates recommendations without applying them — useful for teams that want to review and apply changes via GitOps. "Auto" mode evicts and restarts pods to apply new requests. For a single-replica deployment, this means downtime during the restart. For multi-replica deployments, VPA auto-evicts one pod at a time, respecting PodDisruptionBudgets.

**3. A pod has cpu_request: 1,000m. HPA is set to 70% target utilization. What is the CPU usage threshold that triggers a scale-up?**
70% of 1,000m = 700m. If average CPU across all replicas exceeds 700m, HPA adds replicas. If average drops below 700m, HPA removes replicas (after the scale-down stabilization window, default 5 minutes).

**4. What is the main advantage of Karpenter over Cluster Autoscaler?**
Karpenter directly selects the optimal instance type for each batch of pending pods (bin-packing-aware), does not require pre-defined Auto Scaling Groups, and runs a continuous consolidation loop that removes underutilized nodes. CA is slower to scale up (2-5 min vs 60-90 sec) and less aggressive about consolidation.

**5. Compute the monthly cost savings from scale-to-zero for a 4-node dev cluster that only runs 8 hours/day, 22 workdays/month. Node cost: $0.090/hr.**
Running hours: 8 × 22 = 176 hr/month. Always-on hours: 720 hr/month. Saved hours: 544/month × 4 nodes = 2,176 node-hours × $0.090 = $195.84/month savings.

**6. In the bin-packing example, why does mixing node types (large for memory-heavy, medium for balanced) outperform a uniform medium-only fleet?**
Group C pods (0.5 CPU, 4 GiB) are memory-heavy — 4 GiB memory per 0.5 CPU. On a medium node (4 CPU, 8 GiB), you can fit only 2 such pods before the node is memory-full, wasting 3 CPU. On a large node (8 CPU, 16 GiB), you fit all 4 Group C pods with both dimensions fully consumed. The node's cost is better amortized. Matching node memory-to-CPU ratio to the pod's memory-to-CPU ratio minimizes waste.
