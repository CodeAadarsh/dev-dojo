# Managed Kubernetes (EKS · GKE · AKS) — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 14–20 h  
> **Prerequisites:** Courses 1 & 5, python3 + pyyaml for the config challenges, No cloud account needed — challenges verify config & decisions  
> **Topics:** eks, gke, aks, managed-kubernetes, cloud, autoscaling, iam

---

## About This Course

Run Kubernetes on the big clouds: the managed control-plane model, provisioning (eksctl/gcloud/az, node pools & groups), cloud IAM & workload identity (IRSA / GKE Workload Identity / AKS), cloud networking (VPC CNI, LoadBalancers, private clusters), autoscaling (Cluster Autoscaler, Karpenter), cloud storage & backups, and cost/ops (spot, right-sizing, upgrades, fleets). Challenges verify the manifests & decisions you author — no cloud account required.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Managed vs Self-Managed Kubernetes

> **Module 01 · Course 34** — The first question before any cluster is: *who owns the control plane?* Answering that wrong costs you weeks of surprise toil. This module draws the line, maps the costs, and tells you when crossing back to self-managed is the right call.

### Module 02: Provisioning Clusters

> **Module 02 · Course 34** — Spinning up a cluster is a one-time command. Keeping it reproducible, auditable, and survivable across a blue-green upgrade is an infrastructure design problem. This module covers the right tooling and the failure modes nobody writes in the quickstart.

### Module 03: Cloud IAM & Workload Identity

> **Module 03 · Course 34** — The pod needs to read from S3. You could put an AWS key in a Secret. You should not. The right answer — IRSA on EKS, Workload Identity on GKE, federated identity on AKS — is what separates production-grade from "it works in dev." This module draws the full trust chain.

### Module 04: Cloud Networking

> **Module 04 · Course 34** — Kubernetes networking in a cloud cluster is not the flat `/24` you get from a kind cluster. Pod IPs come from your VPC. LoadBalancers are real cloud resources. Cross-AZ traffic has a line item on the bill. Understanding the cloud CNI is what separates "I applied a YAML and it worked" from "I designed the subnet CIDR and it scaled."

### Module 05: Autoscaling on the Cloud

> **Module 05 · Course 34** — On a local kind cluster you can throw pods at a fixed set of nodes. In production you need the *node fleet itself* to respond to demand. This module covers every layer of autoscaling — from the pod metric to the new physical node — and the sharp edges that separate a working autoscaler from one that looks like it's working until Black Friday.

### Module 06: Cloud Storage & Stateful

> **Module 06 · Course 34** — Stateless pods can land anywhere and die without consequence. Stateful workloads are different: they carry data that outlives the pod, and that data needs to be in the right AZ, on the right disk type, and — when something goes wrong — recoverable. This module is about getting cloud storage right the first time, because the failure modes (data stuck in the wrong zone, an unrecoverable snapshot, a PVC that will never bind) are the kind that cost you hours during an incident.

### Module 07: Cost & Operations

> **Module 07 · Course 34** — Kubernetes makes it easy to spend money. It also makes it easy to hide that spending until your finance team shows you the bill. This module is about the operational discipline that keeps a managed Kubernetes cluster running smoothly over time: right-sizing workloads before they waste money, upgrading clusters without taking down production, managing a fleet of clusters, and building the visibility loop that lets you catch drift before it compounds.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | IRSA / Workload Identity — Scoped Pod Access | Hard | verifier | 35 min | 25 pts |
| 2 | Karpenter NodePool — Spot + Consolidation | Hard | verifier | 40 min | 25 pts |
| 3 | Cloud LoadBalancer — Internal NLB with IP Target Mode | Medium | verifier | 25 min | 20 pts |
| 4 | Wire the Cluster Autoscaler | Hard | verifier | 40 min | 25 pts |
| 5 | Right-size + Spot: FinOps on EKS | Medium | verifier | 30 min | 20 pts |
| 6 | Safe Node-Pool Upgrade | Hard | verifier | 45 min | 25 pts |

### Challenge Objectives

**1. IRSA / Workload Identity — Scoped Pod Access:** Author a ServiceAccount annotated for IRSA (EKS) or Workload Identity (GKE), bind it to a Deployment, and prove the pod never falls back to node-wide IAM credentials.
**2. Karpenter NodePool — Spot + Consolidation:** Author a Karpenter NodePool (+ EC2NodeClass) that provisions spot and on-demand nodes with sane limits, instance constraints, and consolidation — verified by YAML parsing, no cloud account needed.
**3. Cloud LoadBalancer — Internal NLB with IP Target Mode:** Author a Service of type LoadBalancer with the correct AWS annotations for an internal NLB in IP target mode with cross-zone load balancing — verified by YAML parsing, no cloud account needed.
**4. Wire the Cluster Autoscaler:** Author the Cluster Autoscaler Deployment and node-group config with the correct auto-discovery tags and min/max bounds so the CA can find and scale the right node group.
**5. Right-size + Spot: FinOps on EKS:** Given a real workload profile and AWS on-demand/spot pricing, compute the monthly cost and the savings from right-sizing your node type and mixing in spot instances.
**6. Safe Node-Pool Upgrade:** Author the PodDisruptionBudget and Deployment rolling-update settings that guarantee zero disruption during a node-pool drain, with a readiness probe gating traffic.

---

## Suggested Learning Order

```
Module 1: Managed vs Self-Managed Kubernetes
  ↓
Module 2: Provisioning Clusters
  ↓
Module 3: Cloud IAM & Workload Identity
  ↓
Module 4: Cloud Networking
  ↓
Module 5: Autoscaling on the Cloud
  ↓
Module 6: Cloud Storage & Stateful
  ↓
Module 7: Cost & Operations
  ↓
Challenge 1: IRSA / Workload Identity — Scoped Pod Access
  ↓
Challenge 2: Karpenter NodePool — Spot + Consolidation
  ↓
Challenge 3: Cloud LoadBalancer — Internal NLB with IP Target Mode
  ↓
Challenge 4: Wire the Cluster Autoscaler
  ↓
Challenge 5: Right-size + Spot: FinOps on EKS
  ↓
Challenge 6: Safe Node-Pool Upgrade
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
