# FinOps & Cloud Cost Engineering — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 12-18 h  
> **Prerequisites:** Kubernetes fundamentals (Courses 1-5), Some exposure to a public cloud (AWS/GCP/Azure), python3 for challenge verifiers — no packages beyond stdlib  
> **Topics:** finops, cost, cloud, kubernetes, sre, optimization

---

## About This Course

The cloud bill is an engineering problem. This course covers the full FinOps discipline from first principles: unit economics, cloud pricing anatomy (and the traps), Kubernetes cost allocation, rightsizing with VPA, autoscaling economics, spot and savings-plan strategy, the observability cost explosion (cardinality, log volume, LGTM-stack cost), and showback/chargeback culture. Every module has worked math. Every challenge simulates a real cost leak, budget decision, or efficiency audit — no cloud account required.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The FinOps Mindset

In 2022, a Series-A startup received their first month's AWS bill after migrating from a co-located datacenter: $2.4M. No one could explain 60% of it. The engineering director had signed off on the migration assuming cloud costs would "just be like the datacenter bill, but elastic." There was no cost owner, no dashboard, no tagging policy, no budget. The finance team found out from the invoice. That startup's story is not unusual — it's the default state for teams new to cloud.

### Module 02: The Cloud Pricing Model

In late 2023, a Series-B data streaming startup investigated why their AWS bill had nearly doubled in one quarter. Compute spend was flat. The growth was entirely in networking: a misconfigured routing table was sending all S3 traffic through a NAT gateway instead of a VPC Gateway Endpoint. At $0.045/GB processed, 2,000 GB/day of S3 traffic cost $2,700/month in NAT processing fees — plus the NAT gateway hourly charge, plus the internet egress for other services — before any engineer noticed. The fix was a single Terraform line. The discovery took three weeks and an external consultant.

### Module 03: Kubernetes Cost Allocation

A platform team at a mid-size SaaS company received an EKS bill for $340,000 in a quarter. When engineering leadership asked which team had driven the growth, no one could answer. All workloads ran in a single cluster, on shared nodes, billed to a single AWS account. Finance could see the total; engineers could not explain it. That gap — between what the cloud provider charges and what each team actually caused — is the fundamental Kubernetes cost problem. The cloud bill reflects what the nodes cost. It says nothing about which pods are responsible.

### Module 04: Rightsizing and Autoscaling Economics

In 2017, Pinterest's infrastructure team ran a cluster efficiency audit and found that their average CPU utilization was 10-15% — they were paying for nine idle cores for every one that did real work. After 18 months of systematic rightsizing, VPA deployment, and bin-packing improvements, they had eliminated hundreds of servers' worth of waste. The scale of savings, later cited at over $100M, came not from one dramatic change but from applying the same loop — measure, compute p99 + headroom, adjust, repeat — across thousands of workloads. The lesson is that rightsizing is not a one-time audit. It is an engineering process.

### Module 05: Spot and Commitment Strategy

A machine learning team at a fintech company was spending $42,000/month running GPU training jobs on on-demand EC2 instances, 24/7. The jobs were fully checkpointed — every 10 minutes, training state was written to S3. If an instance was terminated mid-run, the job resumed from the last checkpoint. After migrating to a mixed fleet of spot GPU instances with on-demand fallback for the final training stages, their monthly bill dropped to $14,700 — a 65% reduction with zero change to job completion time and no additional engineering beyond adding a checkpoint callback. The only cost was two weeks of work and a Kubernetes node termination handler.

### Module 06: The Observability Cost Problem

In January 2024, a platform team at a mid-size SaaS company added `pod_name` as a label to their `http_request_duration_seconds` histogram during a production incident investigation. The label was useful — it let them see per-pod latency variance during the incident. When the incident ended, the label stayed. By February, Grafana Cloud sent an automated alert: "Active series count has exceeded 5 million on your account." The monthly metrics bill had jumped from roughly $1.20 to $750. Dashboard load times went from 2 seconds to 45 seconds. The cardinality of a single label on a single metric had multiplied the entire metric's series count by 500.

### Module 07: Showback, Chargeback, and Culture

When Monzo, the UK challenger bank, implemented team-level cost dashboards in 2021, they found that two teams — out of roughly 60 — accounted for 40% of total infrastructure spend. Neither team knew. The costs were invisible to them because invoices went to a central finance account and budgets were managed by the platform team. After implementing showback (making each team's cost visible to the team), both teams voluntarily rightsized their workloads within two quarters — no mandate required. The savings came not from enforcement but from visibility: engineers who saw their team's spend as a weekly KPI in their stand-up treated cost the same way they treated latency and error rates.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Find the Cost Leak | Medium | discovery | 25 min | 20 pts |
| 2 | Rightsize the Deployment | Medium | verifier | 35 min | 25 pts |
| 3 | Spot vs On-Demand Math | Medium | verifier | 25 min | 20 pts |
| 4 | Commitment Ladder | Hard | verifier | 50 min | 40 pts |
| 5 | Bin-Packing Efficiency | Hard | verifier | 60 min | 50 pts |
| 6 | Cardinality Explosion | Hard | verifier | 45 min | 40 pts |
| 7 | Log Volume Diet | Medium | verifier | 35 min | 30 pts |
| 8 | Unit Economics Dashboard | Hard | verifier | 50 min | 45 pts |

### Challenge Objectives

**1. Find the Cost Leak:** Given a fake AWS-style monthly bill (JSON), identify the single biggest wasteful line item and extract the flag from its resource metadata.
**2. Rightsize the Deployment:** Given 7 days of pod CPU/memory metrics, write rightsize.py to compute p99+headroom recommendations, then verify against held-out data.
**3. Spot vs On-Demand Math:** Given a workload profile and pricing data, determine whether spot instances save money and compute the expected savings percentage.
**4. Commitment Ladder:** Given 365 days of hourly instance usage data, write recommend.py to find the optimal Reserved Instance commitment level that maximizes savings without over-committing.
**5. Bin-Packing Efficiency:** Given 20 pods with CPU/memory requests and 3 node types with hourly costs, write packer.py to find a valid allocation that minimizes total hourly node cost.
**6. Cardinality Explosion:** Given 4 Prometheus metric definitions with label cardinalities, identify the label causing cardinality explosion, compute total series counts, and determine the order of magnitude.
**7. Log Volume Diet:** Write a log filter that cuts volume by at least 60% while preserving every ERROR-and-above log line, then verify the results.
**8. Unit Economics Dashboard:** Given 12 months of cost and request-volume data, compute cost-per-1000-requests for each month, identify the month where unit cost regressed significantly, and diagnose why.

---

## Suggested Learning Order

```
Module 1: The FinOps Mindset
  ↓
Module 2: The Cloud Pricing Model
  ↓
Module 3: Kubernetes Cost Allocation
  ↓
Module 4: Rightsizing and Autoscaling Economics
  ↓
Module 5: Spot and Commitment Strategy
  ↓
Module 6: The Observability Cost Problem
  ↓
Module 7: Showback, Chargeback, and Culture
  ↓
Challenge 1: Find the Cost Leak
  ↓
Challenge 2: Rightsize the Deployment
  ↓
Challenge 3: Spot vs On-Demand Math
  ↓
Challenge 4: Commitment Ladder
  ↓
Challenge 5: Bin-Packing Efficiency
  ↓
Challenge 6: Cardinality Explosion
  ↓
Challenge 7: Log Volume Diet
  ↓
Challenge 8: Unit Economics Dashboard
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
