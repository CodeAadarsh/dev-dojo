# Spot and Commitment Strategy

A machine learning team at a fintech company was spending $42,000/month running GPU training jobs on on-demand EC2 instances, 24/7. The jobs were fully checkpointed — every 10 minutes, training state was written to S3. If an instance was terminated mid-run, the job resumed from the last checkpoint. After migrating to a mixed fleet of spot GPU instances with on-demand fallback for the final training stages, their monthly bill dropped to $14,700 — a 65% reduction with zero change to job completion time and no additional engineering beyond adding a checkpoint callback. The only cost was two weeks of work and a Kubernetes node termination handler.

Spot instances and commitment purchases (Reserved Instances, Savings Plans) are the two primary price-reduction levers that do not require architecture changes. Getting them right requires understanding when each applies, how to measure whether you are using them effectively, and how to do the break-even math before committing.

---

## 1. Spot Instance Mechanics

Spot instances are unused EC2 capacity that AWS makes available at a discount of 60-70% off on-demand prices. The price fluctuates based on supply and demand in each Availability Zone. When AWS needs the capacity back, it sends a **2-minute interruption notice** via the instance metadata endpoint and the EventBridge Spot interruption event, then terminates the instance.

**Key properties:**

- Interruption is rare but not predictable. Interruption frequency varies by instance type, AZ, and time of day. For common general-purpose instances (m5, m6i), interruption rates are typically 5-15% per day for a given AZ/type combination — meaning you might run a fleet for days without interruption, or see three interruptions in a morning.
- The interruption notice is exactly 2 minutes. Applications have 2 minutes to drain connections, checkpoint state, return jobs to a queue, or initiate a graceful shutdown.
- Spot prices are stable for extended periods. The "real-time auction" framing is misleading — prices change infrequently for most instance types and regions.

**The 2-minute handler:**

For Kubernetes spot nodes, the AWS Node Termination Handler (NTH) listens for the spot interruption event and triggers `kubectl drain` before the instance is terminated:

```bash
# Node Termination Handler installs as a DaemonSet
# When interruption event fires:
#   1. NTH taints the node: node.kubernetes.io/unschedulable
#   2. NTH calls kubectl drain (evicts pods with SIGTERM + gracePeriod)
#   3. Pods should terminate within 2 minutes
#   4. Instance is terminated by AWS
```

For jobs that cannot drain in 2 minutes, design for idempotent retry: return the job unit to its queue (SQS, Kafka consumer group) so another instance picks it up. This is exactly the `image-resize` scenario in Challenge 03 — jobs are individually idempotent, P99 job duration is 90 seconds, so full job completion within 2 minutes is feasible.

---

## 2. Spot Diversification Strategy

The worst-case scenario is building a spot fleet on a single instance type in a single AZ. When AWS reclaims that capacity, your entire fleet is interrupted simultaneously. The mitigation is diversification.

```
DIVERSIFICATION MATRIX — spot fleet for 20 compute instances

             us-east-1a    us-east-1b    us-east-1c
m5.xlarge      3 spots        3 spots       2 spots
m5a.xlarge     2 spots        2 spots       2 spots
m6i.xlarge     2 spots        2 spots       2 spots
─────────────────────────────────────────────────────
Total:         7              7              6  =  20 instances

If AWS interrupts all m5.xlarge in us-east-1a: lose 3 of 20 instances (15%)
  → Remaining 17 instances absorb load temporarily
  → CA/Karpenter provisions replacement instances from remaining types
  → Service degrades but does not fail (assuming HPA headroom of 20%+)

Dangerous (single-AZ, single-type):
  20 × m5.xlarge in us-east-1a only
  AWS interrupts m5.xlarge in us-east-1a: lose all 20 instances at once
```

Karpenter's NodePool configuration supports multi-type, multi-AZ diversification natively:

```yaml
apiVersion: karpenter.sh/v1beta1
kind: NodePool
metadata:
  name: spot-compute
spec:
  template:
    spec:
      requirements:
        - key: karpenter.sh/capacity-type
          operator: In
          values: ["spot", "on-demand"]  # on-demand fallback
        - key: node.kubernetes.io/instance-type
          operator: In
          values:
            - m5.xlarge
            - m5a.xlarge
            - m6i.xlarge
            - m5d.xlarge
            - m6a.xlarge                  # 5 instance types
        - key: topology.kubernetes.io/zone
          operator: In
          values: ["us-east-1a", "us-east-1b", "us-east-1c"]
  disruption:
    consolidationPolicy: WhenUnderutilized
    budgets:
    - nodes: "20%"                        # never disrupt more than 20% at once
```

---

## 3. When Spot Fits — and When It Doesn't

Spot is not appropriate for every workload. The fitness criteria:

```
SPOT FITNESS MATRIX
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Characteristic          Spot-Appropriate    Not Spot-Appropriate
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Statefulness            Stateless pods      Stateful sets (databases)
                        Checkpoint-capable  Long in-memory transactions

Interruption tolerance  Can drain in 2 min  >2 min graceful shutdown required
                        Idempotent jobs     Non-idempotent jobs

Traffic pattern         Batch, async        Synchronous user-facing APIs
                        Background workers    with strict p99 SLA

Fault tolerance         Multiple replicas    Single-replica, singleton

Recovery time           MTTR < 5 min OK     MTTR must be near-zero
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
```

**High-fit use cases:**
- ML training with checkpoint/resume
- Batch data processing (Spark, Flink, Airflow workers)
- CI/CD build agents (stateless, job is retried on interruption)
- Stateless microservice replicas with ≥3 replicas and HPA (losing 1 of 5 is acceptable)
- Log ingestion workers, queue consumers

**Low-fit use cases:**
- Primary database instances (Postgres primary, Redis in-memory store)
- Kubernetes control plane components
- Services with p99 SLA ≤ 50ms (scale-out lag + interruption recovery is too slow)
- Stateful services without fast checkpoint/restore

The common pattern for user-facing services: run 1-2 on-demand replicas as a stable baseline (never interrupted), and use spot for additional replicas beyond the minimum. This provides interruption protection: if all spot replicas are terminated simultaneously, the on-demand baseline handles traffic at degraded capacity while replacements spin up.

---

## 4. Coverage and Utilization Metrics

FinOps tracks two metrics for commitment efficiency:

**Coverage** = the fraction of your compute spend covered by commitments (RIs or SPs) rather than on-demand prices.

```
coverage = committed_spend / (committed_spend + on_demand_spend)

Example:
  Monthly commitments (RIs + SPs): $3,600/month
  Remaining on-demand: $1,440/month
  Total: $5,040/month

  Coverage: $3,600 / $5,040 = 71.4%
```

A coverage rate below 50% means more than half of compute runs at full on-demand price. Industry targets for mature FinOps teams: 70-80% coverage.

**Utilization** = what fraction of your purchased commitment is actually used.

```
utilization = actual_usage_covered_by_commitment / commitment_total

Example:
  Purchased: 1-year RI for 10 × m5.xlarge (at $0.120/hr each)
  Average actual usage: 7.5 instances/hr
  Utilization: 7.5 / 10 = 75%

  Unused commitment: 2.5 instance-hours/hr × $0.120 = $0.30/hr = $216/month wasted
```

A utilization rate below 70% indicates over-commitment: you bought more than you use. The RI cost is sunk (you pay whether or not you use it), so low utilization means you are paying on-demand prices for the excess you use plus paying for RI capacity you do not use.

**The combined dashboard view:**

```
Ideal:   high coverage + high utilization (>75% / >85%)
Waste:   high coverage + low utilization (bought too many commitments)
Cost:    low coverage + high utilization (using a lot on-demand, not committed)
Healthy: moderate coverage, high utilization (conservative but efficient)
```

---

## 5. The Commitment Ladder

The commitment ladder (see Module 02 for the pricing) is a strategic question: how far down the ladder should you go, and for how much capacity?

The standard approach is a **baseline + burst** model:

```
BASELINE (committed): the minimum number of instances running 24/7/365
  → Buy RIs or SPs for this amount
  → Never turn these off, never scale below this level

VARIABLE (on-demand + spot):
  → Scale above baseline for traffic peaks and batch jobs
  → Use spot for batch/async; on-demand for synchronous burst

EXAMPLE (payment-service, 365 days of data as in Challenge 04):
  Minimum usage (p5 of hourly instance count): 7 instances
  Median usage: 11 instances
  p95 (peaks): 18 instances

  Commitment strategy:
    7 × 1-year RI (baseline, 100% utilization guaranteed)
    + 4 × Compute Savings Plan (covers up to median, flexible across types)
    + on-demand/spot for 7-18 instances above baseline
```

**Why not commit to the median (11 instances)?**

If you commit to 11 and usage drops to 7, you are paying for 4 unused RI-hours at $0.120/hr:
```
4 unused instances × $0.120/hr × 720 hr = $345.60/month wasted
```

The optimal commitment level is the one that maximizes net savings without over-committing. This is what Challenge 04's `recommend.py` solves: for each possible commitment level 0-N, compute total annual cost = RI_cost + on-demand_cost_for_excess, then find the minimum.

```
Annual cost at commitment level k:
  = k × ri_1yr_per_hr × 8760                    # always pay for k RIs
  + Σ(max(0, hourly_usage - k)) × on_demand_per_hr  # pay on-demand for excess
```

---

## 6. Break-Even Math for RIs and Savings Plans

The break-even utilization is the minimum fraction of time an instance must run for the RI to be cheaper than on-demand.

**Derivation:**

Let:
- `P_od` = on-demand hourly price
- `P_ri` = RI hourly price (you pay this for all 8,760 hours regardless)
- `u` = fraction of hours the instance actually runs (utilization)

Cost comparison over 1 year:
```
On-demand cost: u × P_od × 8760
RI cost:        P_ri × 8760         (always, whether instance runs or not)

Break-even: u × P_od × 8760 = P_ri × 8760
            u × P_od = P_ri
            u = P_ri / P_od
```

**Using Challenge 04's pricing (illustrative):**
```
P_od = $0.200/hr
P_ri_1yr = $0.120/hr
P_ri_3yr = $0.080/hr

Break-even 1-year RI: u = 0.120 / 0.200 = 0.60 (60%)
Break-even 3-year RI: u = 0.080 / 0.200 = 0.40 (40%)
```

**Interpretation:** If an instance runs more than 60% of the time over the next year, the 1-year RI is cheaper than on-demand. If it runs more than 40% of the time over three years, the 3-year RI wins.

**Worked example — full annual cost comparison:**

```
Scenario: team runs 10 instances, average 85% utilization (they run 85% of hours)

On-demand only:
  10 × 0.85 × $0.200 × 8760 = $14,892/year

Option A: 10 × 1-yr No-Upfront RI:
  10 × $0.120 × 8760 = $10,512/year
  Savings vs on-demand: $4,380/year (29.4%)
  Risk: if utilization drops to 50%, pay for 10 RIs but only use 5:
    RI cost: $10,512 (same)
    On-demand cost: $0 (covered by RI)
    vs on-demand at 50% utilization: 10 × 0.50 × $0.200 × 8760 = $8,760
    RI is MORE expensive at 50% utilization: $10,512 > $8,760

Option B: 7 × 1-yr RI + 3 on-demand:
  RI: 7 × $0.120 × 8760 = $7,358.40
  On-demand (3 instances × 85%): 3 × 0.85 × $0.200 × 8760 = $4,467.60
  Total: $11,826/year
  Savings vs full on-demand: $3,066/year (20.6%)
  At 50% utilization: RI still $7,358.40, on-demand: 3 × 0.50 × $0.200 × 8760 = $2,628
    Total: $9,986.40 vs on-demand only at 50%: $8,760
    Still more expensive if utilization drops significantly — but protected at high utilization

Option C: 7 × 1-yr RI + Compute SP for remaining:
  Savings Plan covers flexible spend at 26% discount — better for variable usage above baseline
```

**The 3-year RI decision:**

3-year RIs offer 60% off but lock you in for 3 years. The question: how certain are you that this workload will exist, in roughly the same instance type, for 3 years?

```
3-yr RI vs 1-yr RI renewal strategy:
  Run 1-yr RI for year 1 and 2 (2 × $0.120 × 8760) = $2,102.40
  vs 3-yr RI for years 1+2 portion: (2/3 × $0.080 × 8760 × 3) = $1,401.60
  
  Remaining year 3: 1-yr RI = $0.120 × 8760 = $1,051.20
  vs 3-yr RI year 3: already paid in year 1 ($0 additional)

  Total 3-year comparison:
    Three 1-yr RIs: 3 × $0.120 × 8760 = $3,153.60
    One 3-yr RI:    $0.080 × 8760     = $700.80 × 3 = ... 
    
  Wait, the 3-yr RI is per-hour pricing too:
    3-yr RI total: $0.080/hr × 8760 hr × 3 yr = $2,102.40 (3 years)
    Three sequential 1-yr RIs: $0.120 × 8760 × 3 = $3,153.60 (3 years)
    3-yr RI saves: $3,153.60 - $2,102.40 = $1,051.20 over 3 years

  For 10 instances: $10,512 saved over 3 years — significant
  But you forgo the ability to change instance type for 3 years
```

---

## Debugging

**How to audit spot and commitment efficiency:**

```bash
# 1. Check spot interruption rate in CloudWatch (AWS)
# Metric: EC2/SpotInstanceInterruptions
# If your fleet sees >5% interruptions/day, diversify further across instance types and AZs

# 2. Find underutilized RIs (AWS CLI)
aws ce get-reservation-utilization \
  --time-period Start=$(date -d "30 days ago" +%Y-%m-%d),End=$(date +%Y-%m-%d) \
  --granularity MONTHLY \
  --query 'UtilizationsByTime[*].Total.UtilizationPercentage'

# 3. Check Savings Plan coverage
aws ce get-savings-plans-coverage \
  --time-period Start=$(date -d "30 days ago" +%Y-%m-%d),End=$(date +%Y-%m-%d) \
  --granularity MONTHLY

# 4. Find on-demand instances that could be covered by existing commitments
# In AWS Cost Explorer: Commitments → Savings Plans → View Uncovered Usage

# 5. Identify spot-eligible workloads in Kubernetes
# Look for: stateless deployments with >1 replica, batch jobs, HPA-enabled services
kubectl get deployments -A -o jsonpath='{range .items[*]}{.metadata.namespace}/{.metadata.name}: replicas={.spec.replicas}{"\n"}{end}' | grep -v 'replicas=1'
# Single-replica deployments are generally NOT spot candidates
# Multi-replica deployments (3+) with HPA are strong spot candidates
```

**Three commitment audit questions:**
1. What is your RI/SP utilization rate? Below 70% means over-committed — sell unused RIs on the RI Marketplace or let 1-year RIs expire and right-size the renewal.
2. What is your on-demand coverage rate? Above 40% of compute at on-demand prices means under-committed — analyze the usage pattern and buy coverage for the stable baseline.
3. Which instance types appear most in your on-demand usage? Those are the top candidates for RI/SP coverage. Start with the highest on-demand spend lines in Cost Explorer.

---

## Checkpoint

**1. What is the break-even utilization formula for a Reserved Instance?**
`u = P_ri / P_od` where `P_ri` is the RI hourly price and `P_od` is the on-demand hourly price. If actual utilization exceeds this fraction, the RI is cheaper over the commitment period.

**2. Using the illustrative prices from Challenge 04 ($0.200/hr on-demand, $0.120/hr 1-yr RI), compute the break-even utilization and the annual savings for a fleet of 10 instances running at 90% utilization.**
Break-even: 0.120 / 0.200 = 60%. 90% > 60%, so the RI wins.
On-demand: 10 × 0.90 × $0.200 × 8,760 = $15,768/year.
1-yr RI: 10 × $0.120 × 8,760 = $10,512/year.
Savings: $5,256/year.

**3. Why does the commitment ladder recommend committing to p5 usage (the minimum) rather than mean (average) usage?**
If you commit to mean usage and actual usage drops below mean (which happens 50% of the time by definition), you are paying for RI capacity you do not use. The RI is sunk cost — you pay whether or not the instance runs. Committing only to your reliable minimum guarantees the RI is fully utilized. Cover the variable portion with on-demand or Savings Plans.

**4. A stateless API deployment runs 6 replicas. Can it use spot instances? What conditions make it appropriate?**
Yes, if: (1) replicas ≥ 3 (losing one or two to interruption leaves the service functional), (2) HPA is configured to scale back up quickly after interruption, (3) the graceful shutdown period fits within the 2-minute interruption window. The recommended pattern: keep 1-2 replicas on on-demand and run the rest on spot.

**5. What is the difference between spot coverage and spot utilization?**
Coverage = fraction of total compute spend running on spot (or commitments). Utilization = how well you're using what you've committed. These are independent: you can have high spot coverage (lots of spot instances) but low spot utilization if many spot instances are idle. For spot, the goal is high coverage on eligible workloads; utilization is typically not measured for spot since you don't pre-commit.

**6. Why is a 3-year RI more risky than three sequential 1-year RIs even though the discount is larger?**
The 3-year commitment locks you to a specific instance type, region, and OS for 36 months. If the workload changes (instance family migration, region expansion, OS change, service decommission), the RI cannot be used and you continue paying. Sequential 1-year RIs allow you to re-evaluate annually. The additional discount (60% vs 40%) must be weighed against the probability that the workload changes within 3 years.
