# Platform Engineering & DevEx — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 14–18 h  
> **Prerequisites:** Courses 1 & 5, Helm/Kustomize familiarity helps  
> **Topics:** platform, helm, kustomize, operators, crossplane, policy, multi-tenancy

---

## About This Course

Build the platform other teams build on: Helm & Kustomize mastery, writing your own operators/CRDs, Crossplane for infra-as-API, multi-tenancy & namespaces-as-a-service, policy-as-code (Kyverno/OPA), and internal developer platforms / golden paths (Backstage).

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Helm, Deeply

> **Module 01 · Course 09** — You know `helm install` and `helm upgrade`. This module covers what's actually happening: how templates are evaluated, how named helpers DRY up repetition, how dependencies compose charts, how hooks sequence workload operations, and how to ship a chart that passes a chart-testing gate. The goal is to graduate from "Helm user" to "chart author."

### Module 02: Kustomize, Deeply

> **Module 02 · Course 09** — Kustomize is built into `kubectl apply -k` and ships with every Kubernetes distribution. It doesn't template — it *patches* structured YAML in place. Understanding exactly how the two patch types work, how generators produce objects with rolling-restart semantics, and how components avoid copy-paste across environments will save you from the subtle bugs that come from treating Kustomize as "simple Helm."

### Module 03: Operators & CRDs

> **Module 03 · Course 09** — A CRD (CustomResourceDefinition) makes the Kubernetes API extensible: you define a new resource type, and it lives natively in etcd, accessible via `kubectl`, protected by RBAC, observable in events — just like a Deployment. An Operator pairs a CRD with a controller that watches instances of that CRD and drives the cluster toward the desired state. This is the architecture behind cert-manager, the Prometheus Operator, Argo CD, Crossplane, and most of the serious Kubernetes ecosystem.

### Module 04: Crossplane & Infra-as-API

> **Module 04 · Course 09** — Terraform provisions infra. Kubernetes reconciles state. What if provisioning infra *was* reconciling state? Crossplane merges the two worlds: your cloud resources become custom Kubernetes objects, and the same `kubectl apply` that scales your app now creates an RDS instance. The cluster becomes the control plane *for* your control planes.

### Module 05: Policy-as-Code

> **Module 05 · Course 09** — RBAC controls *who* can do what. Policy controls *what* they're allowed to produce. These are complementary, not redundant: RBAC can prevent a developer from running `kubectl apply` as cluster-admin, but it cannot stop them from submitting a `hostNetwork: true` pod in a namespace they legitimately own. Policy-as-code closes that gap at the admission layer — before anything reaches etcd.

### Module 06: Multi-Tenancy & Internal Developer Platforms

> **Module 06 · Course 09** — A cluster shared by multiple teams is a cluster looking for an incident. Not because teams are malicious — because the blast radius of "my pod requesting 64 CPUs" isn't scoped to the requester. Multi-tenancy is the set of controls that turns shared infrastructure into something as safe as siloed infrastructure, without the per-team cluster cost.

---

## Challenges

This course has **7 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Helm Chart with Values Override | Hard | verifier | 30 min | 25 pts |
| 2 | Kustomize Overlay for Production | Hard | verifier | 30 min | 25 pts |
| 3 | Kyverno: Require Pod Labels | Hard | verifier | 35 min | 30 pts |
| 4 | Provision a Tenant Namespace | Hard | verifier | 30 min | 25 pts |
| 5 | Custom Resource API — Environment | Hard | verifier | 35 min | 30 pts |
| 6 | ApplicationSet — Multi-Env GitOps | Hard | verifier | 40 min | 30 pts |
| 7 | Crossplane: Author an XRD, Composition & Claim | Hard | verifier | 45 min | 35 pts |

### Challenge Objectives

**1. Helm Chart with Values Override:** Scaffold a Helm chart, then install it as release 'portal' into dojo-helm2 with a values override that sets replicaCount=2 and pins the image to nginx:1.27-alpine.
**2. Kustomize Overlay for Production:** Build a base Kustomize configuration and a 'prod' overlay that patches replicas to 3 and adds an env label, then apply it to the cluster with kubectl apply -k.
**3. Kyverno: Require Pod Labels:** Author a Kyverno ClusterPolicy in Enforce mode that blocks pod creation in namespace dojo-policy unless both 'app' and 'team' labels are present — the admission gate that makes label-based observability and cost attribution enforceable.
**4. Provision a Tenant Namespace:** Build the namespace governance layer for a new tenant: ResourceQuota, LimitRange, and a scoped RoleBinding — the three primitives that turn a namespace into a safe multi-tenant unit.
**5. Custom Resource API — Environment:** Extend the Kubernetes API with a namespaced Environment CRD (group platform.dojo, schema-validated spec.tier) and instantiate it — the fundamental move when building a platform API.
**6. ApplicationSet — Multi-Env GitOps:** Replace per-environment Application objects with a single ArgoCD ApplicationSet using a list generator — the GitOps pattern that scales from 2 envs to 200 without YAML sprawl.
**7. Crossplane: Author an XRD, Composition & Claim:** Define a Crossplane CompositeResourceDefinition, a Composition that targets it, and file a Claim — building the complete three-layer infra API that developers interact with instead of cloud consoles.

---

## Suggested Learning Order

```
Module 1: Helm, Deeply
  ↓
Module 2: Kustomize, Deeply
  ↓
Module 3: Operators & CRDs
  ↓
Module 4: Crossplane & Infra-as-API
  ↓
Module 5: Policy-as-Code
  ↓
Module 6: Multi-Tenancy & Internal Developer Platforms
  ↓
Challenge 1: Helm Chart with Values Override
  ↓
Challenge 2: Kustomize Overlay for Production
  ↓
Challenge 3: Kyverno: Require Pod Labels
  ↓
Challenge 4: Provision a Tenant Namespace
  ↓
Challenge 5: Custom Resource API — Environment
  ↓
Challenge 6: ApplicationSet — Multi-Env GitOps
  ↓
Challenge 7: Crossplane: Author an XRD, Composition & Claim
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
