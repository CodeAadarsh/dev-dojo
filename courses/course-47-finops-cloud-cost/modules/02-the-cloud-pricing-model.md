# The Cloud Pricing Model

In late 2023, a Series-B data streaming startup investigated why their AWS bill had nearly doubled in one quarter. Compute spend was flat. The growth was entirely in networking: a misconfigured routing table was sending all S3 traffic through a NAT gateway instead of a VPC Gateway Endpoint. At $0.045/GB processed, 2,000 GB/day of S3 traffic cost $2,700/month in NAT processing fees — plus the NAT gateway hourly charge, plus the internet egress for other services — before any engineer noticed. The fix was a single Terraform line. The discovery took three weeks and an external consultant.

Cloud pricing is not a single price. It is a matrix of purchase models, resource types, usage patterns, and topology decisions that multiply together. This module maps the full matrix so you can read a bill and explain every line before the consultant is called.

---

## 1. Purchase Models: The Commitment Risk Ladder

Every cloud workload sits somewhere on a commitment ladder. Moving down the ladder trades flexibility for lower unit price. The engineering challenge is correctly assessing how much commitment risk each workload can carry.

```
COMMITMENT RISK LADDER  (m5.xlarge, illustrative 2025/2026 AWS us-east-1 prices)
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
Rung   Model                 $/hr    $/month   vs On-Demand   Risk
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
  1    On-Demand             0.200   144.00    baseline       none; pay-as-you-go
  2    Compute Savings Plan  0.148   106.56    -26%           1 or 3 yr spend commit
       (1yr, no upfront)
  3    RI 1yr no-upfront     0.120    86.40    -40%           1 yr, specific instance
  4    RI 3yr no-upfront     0.080    57.60    -60%           3 yr, specific instance
  5    Spot                  ~0.065  ~46.80    ~-67%          can be interrupted anytime
━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━━
```

**On-Demand** is the baseline: no commitment, no discount. Use it for unpredictable workloads, new services whose usage pattern is unknown, and burst capacity above your committed baseline.

**Savings Plans** introduced in 2019 are AWS's response to the complexity of Reserved Instances. A Compute Savings Plan commits you to a dollar-per-hour spend (e.g., $5/hr) for one or three years. In exchange, you get ~26% off any EC2 usage, regardless of instance family, AZ, or operating system. The flexibility is worth the lower discount versus a narrow RI.

**Reserved Instances (RIs)** commit you to a specific instance type in a specific region for 1 or 3 years. In return, you get deeper discounts than Savings Plans. A 1-year No-Upfront RI for m5.xlarge saves 40%; a 3-year saves 60%. The trap: if the workload changes (instance type migration, region shift, shutdown), you either convert the RI (possible but limited) or sell it on the RI Marketplace (at a loss).

**Spot Instances** are unused EC2 capacity that AWS rents at deep discounts. When AWS needs the capacity back, it sends a 2-minute interruption notice and terminates the instance. For workloads that can handle interruption — stateless services, batch jobs, ML training — spot can achieve 60-70% off on-demand prices. Spot is covered in depth in Module 05.

---

## 2. Compute Pricing Anatomy

EC2 instance prices encode four choices: instance family, size, tenancy, and operating system.

**Instance families** are the most consequential choice for cost efficiency:

| Family  | Ratio (CPU:Memory) | Use case                      | Example    |
|---------|--------------------|-------------------------------|------------|
| General | 1:4 (vCPU:GiB)     | Web servers, app tiers        | m5.xlarge  |
| Compute | 1:2                | CPU-intensive: encoding, math | c5.xlarge  |
| Memory  | 1:8+               | Caches, databases             | r5.xlarge  |
| Storage | local NVMe         | High IOPS: Cassandra, Redis   | i3.xlarge  |

A Java application with a 4 GB heap running on an m5.xlarge (16 GB) wastes 12 GB of memory. The same application might fit on a c5.xlarge (8 GB) at ~$0.17/hr vs $0.200/hr — a 15% compute savings. The right family for your workload can save as much as a Reserved Instance commitment.

**Burstable instances** (t3, t4g) introduce another dimension. t3.medium costs ~$0.0416/hr but accumulates CPU credits when idle and spends them during bursts. If the application sustains >20% CPU (the baseline for t3.medium), it enters "unlimited burst" mode and incurs CPU credit charges on top of the hourly rate. Many teams discover this only when a cron job runs and the t3 bill spikes. For consistently >20% CPU workloads, a fixed-performance instance is cheaper.

**Rightsizing by the numbers:**

A team running 48 replicas of `order-processor` on m5.xlarge nodes (as in Challenge 02) spends:
```
48 replicas × $0.200/hr × 24 hr × 30 days = $6,912/month
```

If a p99+20% headroom analysis (Module 04) shows the service needs only 30 instances:
```
Potential savings: 18 instances × $0.200 × 720 hr = $2,592/month
```

That $2,592/month stays in the team's budget or funds new features. This is why rightsizing analysis is not an optional FinOps exercise — it is recurring, computable savings.

---

## 3. The DATA TRANSFER Trap

Data transfer is the most reliably-missed line on a cloud bill. Compute costs are visible in the architecture diagram. Data transfer costs are invisible until the invoice.

**The three data transfer charges that surprise teams:**

**1. Internet Egress**
Traffic leaving AWS to the public internet costs ~$0.09/GB (first 10 TB/month, AWS us-east-1, illustrative). Inbound (ingress) is free. This asymmetry means: a service that receives 1 TB/day for free but serves 100 GB/day pays:
```
100 GB/day × 30 days × $0.09/GB = $270/month in egress
```

For a CDN-less API serving users globally, egress charges grow directly with request payload size. A 10% reduction in response payload size is a 10% reduction in egress cost — and a latency improvement.

**2. Cross-AZ Data Transfer**
Traffic between EC2 instances in different Availability Zones costs $0.01/GB in each direction (AWS, illustrative) — $0.02/GB round-trip. This is designed to be "cheap enough to ignore," but microservices architectures make it costly at scale.

```
Cross-AZ cost model for a 10-service architecture:
  Avg service-to-service traffic: 20 GB/day per pair
  Pairs that cross AZs: 20 service pairs × 50% cross-AZ rate = 10 pairs
  Daily cross-AZ cost: 10 pairs × 20 GB × $0.02/GB = $4/day = $120/month

Scale to 50 services (100 pairs):
  100 pairs × 10 GB/day × 50% × $0.02 = $10/day = $300/month
```

The fix: deploy each service's pods with zone-aware topology spread constraints and configure clients to prefer same-zone endpoints. Istio's `localityLbSetting` or the native `topologyAwareHints` feature in Kubernetes can reduce cross-AZ traffic by 60-80%.

**3. NAT Gateway**
A NAT gateway enables outbound internet access from private subnets. It charges $0.045/hr (always, even idle) plus $0.045/GB processed (all traffic, both directions through the NAT).

The critical mistake: S3, DynamoDB, and other AWS services have free Gateway VPC Endpoints. If your instances in a private subnet reach S3 over the internet (through the NAT) instead of the VPC endpoint, every byte costs $0.045/GB.

```
NAT gateway trap — S3 traffic misrouted:
  Hourly charge:   $0.045/hr × 24 × 30 = $32.40/month (always on)
  Data charge:     2,000 GB/day × 30 days × $0.045/GB = $2,700/month
  ─────────────────────────────────────────────────────────────────
  Total NAT cost:  $2,732.40/month

With a free VPC Gateway Endpoint:
  Total cost:      $0/month

Savings:           $2,732.40/month = $32,789/year
```

This is exactly the class of waste that Challenge 01 surfaces. VPC Gateway Endpoints for S3 and DynamoDB should be in every Terraform module — they cost nothing and prevent this category of waste entirely.

---

## 4. Storage Tiers and the IOPS Trap

Storage pricing has two orthogonal dimensions: capacity and performance. Getting the combination wrong in either direction wastes money.

**EBS volume types (AWS, illustrative 2025/2026):**

| Type   | $/GB-month | IOPS included    | Additional IOPS   | Throughput      |
|--------|-----------|-------------------|-------------------|-----------------|
| gp3    | $0.08     | 3,000 (always)    | $0.005/IOPS/month | $0.040/MiB/s    |
| gp2    | $0.10     | 3 IOPS/GB (burst) | none              | burst to 250 MiB/s |
| io2    | $0.125    | 100-64,000 IOPS   | $0.065/IOPS/month | 1,000 MiB/s     |
| st1    | $0.045    | throughput-opt    | n/a               | 500 MiB/s       |
| sc1    | $0.015    | cold HDD          | n/a               | 250 MiB/s       |

**The gp2 → gp3 migration** is the simplest storage optimization available. gp2 charges $0.10/GB and ties IOPS to capacity (3 IOPS/GB — so a 100 GB volume gets 300 IOPS burst). gp3 charges $0.08/GB and provides 3,000 IOPS free, with the ability to provision up to 16,000 IOPS independently of capacity. For most workloads:

```
gp2, 500 GB volume:
  Storage: 500 GB × $0.10 = $50.00/month
  IOPS: 500 × 3 = 1,500 IOPS baseline (burst to 3,000 with credits)

gp3, 500 GB volume (same workload):
  Storage: 500 GB × $0.08 = $40.00/month
  IOPS: 3,000 included free
  Savings: $10.00/month per volume (20%)
```

The migration is a one-line Terraform change and zero downtime for most volumes.

**The io2 trap:** teams provision io2 volumes for "high performance" databases without measuring actual IOPS. A 1,000 IOPS io2 volume at $0.065/IOPS/month costs $65/month in IOPS provisioning alone — plus $0.125/GB for the capacity. A gp3 volume provides 3,000 IOPS free and costs less per GB. Only when IOPS requirements genuinely exceed 16,000 does io2 become necessary.

**S3 storage tiers:**

| Tier                     | $/GB-month | Retrieval       | Minimum duration |
|--------------------------|-----------|-----------------|------------------|
| Standard                 | $0.023    | free            | none             |
| Infrequent Access (IA)   | $0.0125   | $0.01/GB        | 30 days          |
| Glacier Instant          | $0.004    | $0.03/GB        | 90 days          |
| Glacier Deep Archive     | $0.00099  | $0.02/GB (bulk) | 180 days         |

An object accessed more than twice per month costs less in S3 Standard than S3-IA once retrieval fees are included. S3 Intelligent-Tiering automates the tier placement for $0.0025/1,000 objects monitored — worth it for buckets with unpredictable access patterns.

For a Loki-on-S3 deployment: logs ingested 30+ days ago are almost never queried for routine operations. Moving Loki's S3 backend for data older than 30 days to S3-IA saves 46% on storage for that segment:
```
Months 2-6 of log data: 5 × 3,000 GB × ($0.0125 - $0.023) = -$157.50/month savings
(negative = savings vs keeping in Standard)
= $157.50/month saved on historical storage tiers alone
```

---

## 5. The Free-Tier Cliff

AWS, GCP, and Azure all offer "always free" tiers to onboard new users. The cliff happens when usage crosses a free-tier boundary and billing starts with no warning.

**Common free-tier cliffs that have surprised teams:**

```
Service         Free tier                      First paid tier
──────────────────────────────────────────────────────────────
S3              5 GB storage                   $0.023/GB
                20,000 GET requests/month      $0.0004/1,000 GETs
Lambda          1M invocations/month           $0.20/1M invocations
DynamoDB        25 GB storage                  $0.25/GB
                25 WCU + 25 RCU                $0.00065/WCU-hour
Data Transfer   1 GB egress/month (EC2→internet)  $0.09/GB
CloudWatch Logs 5 GB ingest/month              $0.50/GB (us-east-1)
                10 GB storage/month            $0.03/GB/month
```

The CloudWatch Logs cliff is the most dangerous for Kubernetes teams. At 5 GB/month free, a 10-node cluster with the fluentd log driver running at default verbosity consumes the free tier in hours. At $0.50/GB ingest, a cluster generating 1 GB/day of logs costs:
```
1 GB/day × 30 days × $0.50/GB = $15/month ingest
+ 30 GB stored × $0.03/GB = $0.90/month storage
= $15.90/month per cluster
```

Multiply by 10 clusters in a large organization: $1,590/month in log costs — for the same logs that could be retained on Loki+S3 for $1-2/month.

The free-tier trap in production: a startup's staging environment uses the free tier. When they clone the environment to production, usage is 10x. No budget alert exists for staging-to-production promotion. The first production invoice arrives four weeks after launch.

---

## Debugging

**How to find data transfer costs in a live environment:**

```bash
# 1. Check if S3 traffic is going through NAT gateway (should be zero for S3)
# In AWS Console: VPC → NAT Gateways → check "Bytes Processed" metric
# If this is > 0 and you have S3 access from private subnets, you're paying unnecessarily

# 2. Find cross-AZ traffic in AWS Cost Explorer
# Group by: Usage Type, filter by "DataTransfer-Regional"
# Any line matching "APN1-DataTransfer-Regional" is cross-AZ

# 3. Find orphaned EBS volumes (detached = you're paying for capacity with no data on it)
aws ec2 describe-volumes \
  --filters "Name=status,Values=available" \
  --query 'Volumes[*].[VolumeId,Size,VolumeType,CreateTime]' \
  --output table

# 4. Find gp2 volumes that could be migrated to gp3
aws ec2 describe-volumes \
  --filters "Name=volume-type,Values=gp2" \
  --query 'Volumes[*].[VolumeId,Size,Iops]' \
  --output table

# 5. Estimate cross-AZ pod traffic in Kubernetes
# Check if pods in the same service are spreading across AZs
kubectl get pods -o wide -n <namespace> | awk '{print $7}' | sort | uniq -c
# If pods are in multiple zones and talk frequently, cross-AZ cost is likely
```

**Three questions for every new workload:**
1. Does it write to S3 or DynamoDB? If yes, is there a VPC Gateway Endpoint in every VPC?
2. What AZ does the heaviest traffic flow through? Is the data consumer in the same AZ as the producer?
3. What is the egress-to-compute cost ratio? A service with $10 compute/$200 egress has an architecture problem, not a compute problem.

---

## Checkpoint

**1. What are the five purchase models on the commitment ladder, in order of increasing discount?**
On-Demand (baseline), Compute Savings Plan (~26% off), Reserved Instance 1yr (~40% off), Reserved Instance 3yr (~60% off), Spot (~60-70% off, interruptible).

**2. An m5.xlarge is on-demand at $0.200/hr. How much does a team save per month by moving to a 1-year No-Upfront RI at $0.120/hr?**
Savings = ($0.200 - $0.120) × 720 hr = $0.080 × 720 = $57.60/month per instance. For a fleet of 10 instances: $576/month = $6,912/year.

**3. Why is a Savings Plan more flexible than a Reserved Instance?**
A Savings Plan commits to a dollar-per-hour spend, not a specific instance type. It applies automatically to any EC2 usage (any family, AZ, OS) up to the committed rate. An RI locks to a specific instance type, region, and OS — changing any of those requires conversion or RI Marketplace resale.

**4. A service runs in a private subnet and makes heavy calls to S3. How do you eliminate the NAT gateway cost for that traffic?**
Create a VPC Gateway Endpoint for S3 (free) and add a route table entry pointing S3 prefix lists to the endpoint. Traffic now flows over the AWS network backbone, not through the NAT gateway. The NAT gateway processing charge for S3 traffic drops to zero.

**5. Compute the monthly cost of NAT gateway data charges for 500 GB/day of traffic. What is the annual cost?**
500 GB/day × 30 days = 15,000 GB/month × $0.045/GB = $675/month. Plus hourly: $0.045 × 720 = $32.40/month. Total: $707.40/month = $8,488.80/year. The VPC endpoint saves this entirely.

**6. A gp2 volume is 400 GB. What is the monthly storage cost? What would the same workload cost on gp3?**
gp2: 400 GB × $0.10 = $40.00/month. gp3: 400 GB × $0.08 = $32.00/month. Savings: $8/month = $96/year per volume. The gp3 also provides 3,000 baseline IOPS free vs gp2's 1,200 IOPS baseline (3 IOPS/GB × 400 GB). Both the cost and the performance improve.
