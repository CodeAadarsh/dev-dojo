# Kubernetes Operators Deep — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 20-28 h  
> **Prerequisites:** course-22 Go for Cloud-Native, kubebuilder CLI (v3.14+), controller-gen (bundled with kubebuilder), kind + kubectl, Go 1.22+, Courses 1, 5, 9 for Kubernetes internals context  
> **Topics:** kubernetes, operators, controllers, crd, go, kubebuilder, webhooks, controller-runtime, finalizers, admission, envtest

---

## About This Course

Go from competent K8s user to operator author. Eight modules drill every layer: the controller-pattern and reconcile loop from first principles; CRD authoring with OpenAPI v3 validation; controller-runtime internals (SharedIndexInformer, work queue, cache coherence traps); writing production-grade reconcilers with SetControllerReference and server-side apply; finalizer lifecycle including the namespace-wedging deadlock; the standard Conditions pattern with observedGeneration; validating and mutating admission webhooks with cert-manager wiring; and operating operators in production (leader election, RBAC least-privilege, envtest, OLM). Eight challenges validate each layer against a live kind cluster or envtest API server. Build on course-22 Go for Cloud-Native.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Controller Pattern

The Prometheus Operator watches tens of thousands of ServiceMonitor objects across hundreds of namespaces and keeps Prometheus scrape configurations in sync — no human intervention required. The cert-manager controller renews expiring certificates automatically days before they expire. Both are controllers: processes that observe the world, compare it to a declared goal, and act to close the gap. This module explains the foundational pattern that makes all of that possible.

### Module 02: CRDs and the API Machinery

The CloudNativePG operator defines a `Cluster` CRD — a PostgreSQL cluster as a Kubernetes object. Creating a `Cluster` with `spec.instances: 3` is enough to get a three-node Postgres cluster with replication, PVCs, and failover. None of this would be possible without CustomResourceDefinitions teaching the API server about entirely new resource types. This module explains how CRDs work from the API server's perspective: schema validation, subresources, versioning, and the structural schema rules that determine whether the API server accepts or rejects your type definition.

### Module 03: Controller-Runtime Internals

An SAP internal operator managing tenant-scoped resources started logging 50 reconciles per second for a single object — a feedback loop burning CPU and hammering the API server with spurious patch calls. The root cause was not obvious from the reconciler code alone; it required understanding exactly how controller-runtime routes events from the API server to reconcile calls, when the work queue deduplicates, and when the informer cache produces stale reads that cause the loop. This module opens the black box.

### Module 04: Writing a Reconciler

The cert-manager controller reconciles `Certificate` objects against a chain of `CertificateRequest`, `Order`, and `Challenge` resources — a full ACME flow expressed as owned child objects, each with its own lifecycle and status conditions. Every one of those flows starts with the same kubebuilder scaffold and the same reconcile function shape. This module takes you from `kubebuilder init` to a fully working Website operator that creates, updates, and self-heals Deployments and Services.

### Module 05: Finalizers and Deletion

A platform team's CI/CD operator registered pipeline namespaces in an internal service catalog on creation. When the namespace was deleted, the catalog entry was never removed — the cleanup function was never called. After six months: 3,000 stale catalog entries, some pointing to recycled tenant namespaces now belonging to different teams, causing pipeline routing errors. The fix was a finalizer. The first implementation had a different bug: the cleanup called an internal API that went down for maintenance, and every pipeline namespace in production stuck in `Terminating` for four hours. This module covers both failure modes and the patterns that prevent them.

### Module 06: Status, Conditions, and Observability

The CloudNativePG operator exposes 15+ conditions on its `Cluster` CRD — `Ready`, `Continuous Archiving`, `Backup In Progress`, `Instance Healthy` — each with the standard `type/status/reason/message/lastTransitionTime` structure. SREs can write `kubectl wait --for=condition=Ready cluster my-pg --timeout=5m` in CI pipelines. Alerting rules query `kube_customresource_status_condition` exported by kube-state-metrics. All of this is possible because the operator follows the standard conditions pattern precisely. Deviating from it (custom string fields, non-standard status structures) breaks every tool that depends on the convention.

### Module 07: Admission Webhooks

Cert-manager's validating webhook rejects Certificate objects with duplicate DNS names or unreachable ACME servers before they reach etcd — the user gets an immediate, actionable error message instead of a reconcile loop that silently fails later. OPA Gatekeeper's mutating webhook injects resource limits on every Pod that lacks them, enforcing policy without requiring every developer to remember. These patterns are only possible with admission webhooks. They are also the most dangerous component in an operator — a webhook that is down or misconfigured can prevent any new workloads from being scheduled, bringing the cluster to a halt.

### Module 08: Production Operators

The Prometheus Operator has been in production since 2016 and manages Prometheus clusters in thousands of organizations. cert-manager handles certificate lifecycle for millions of certificates per day. CloudNativePG runs production PostgreSQL at multiple Fortune 500 companies. All of these started as simple Level 1 operators (apply some resources when a CRD is created) and evolved toward higher maturity levels over years of production incidents, feature requests, and hard-won operational experience. This module covers what it takes to get from "my operator works in kind" to "my operator runs safely in production clusters used by hundreds of developers."

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Define a CRD | Easy | verifier | 25 min | 20 pts |
| 2 | First Reconciler | Medium | verifier | 40 min | 30 pts |
| 3 | Reconcile Drift | Medium | verifier | 35 min | 30 pts |
| 4 | Finalizer Cleanup | Hard | verifier | 55 min | 40 pts |
| 5 | Status Conditions | Medium | verifier | 35 min | 30 pts |
| 6 | Validating Webhook | Hard | verifier | 60 min | 40 pts |
| 7 | Stuck Finalizer Forensics | Hard | discovery | 45 min | 40 pts |
| 8 | Envtest Unit Reconcile | Insane | verifier | 90 min | 50 pts |

### Challenge Objectives

**1. Define a CRD:** Author a Website CRD with OpenAPI v3 validation; apply it to kind; watch the API server enforce your schema rules before any controller runs.
**2. First Reconciler:** Implement a reconciler that creates a Deployment and Service for every Website CR, with correct owner references; validate with the controller-runtime fake client.
**3. Reconcile Drift:** Make the Website reconciler detect and self-heal Deployment replica drift — the core of level-triggered control.
**4. Finalizer Cleanup:** Add a finalizer that cleans up an external ConfigMap registry on CR deletion; prove no object gets stuck and cleanup is idempotent.
**5. Status Conditions:** Implement the standard metav1.Condition pattern on the Website CR with correct observedGeneration; prove conditions reflect reality after a spec change.
**6. Validating Webhook:** Implement a validating admission webhook that rejects Website CRs with non-https URLs; test it with controller-runtime's envtest webhook support.
**7. Stuck Finalizer Forensics:** A namespace is stuck in Terminating because of a bad finalizer on a Website CR. Diagnose the state, find the finalizer string, and determine the correct unblock procedure.
**8. Envtest Unit Reconcile:** Write an envtest-based integration test that creates a Website CR against a real kube-apiserver binary and asserts the reconciler asynchronously produces an owned Deployment with correct replicas.

---

## Suggested Learning Order

```
Module 1: The Controller Pattern
  ↓
Module 2: CRDs and the API Machinery
  ↓
Module 3: Controller-Runtime Internals
  ↓
Module 4: Writing a Reconciler
  ↓
Module 5: Finalizers and Deletion
  ↓
Module 6: Status, Conditions, and Observability
  ↓
Module 7: Admission Webhooks
  ↓
Module 8: Production Operators
  ↓
Challenge 1: Define a CRD
  ↓
Challenge 2: First Reconciler
  ↓
Challenge 3: Reconcile Drift
  ↓
Challenge 4: Finalizer Cleanup
  ↓
Challenge 5: Status Conditions
  ↓
Challenge 6: Validating Webhook
  ↓
Challenge 7: Stuck Finalizer Forensics
  ↓
Challenge 8: Envtest Unit Reconcile
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
