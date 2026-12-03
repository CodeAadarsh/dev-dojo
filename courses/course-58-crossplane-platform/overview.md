# Crossplane & Platform APIs — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Topics:** crossplane, platform-engineering, kubernetes, iac, compositions

---

## About This Course

Master Crossplane as the control plane backbone for internal developer platforms. You will design and ship production-grade composite resources — writing XRDs, Compositions, and patch-and-transform pipelines that abstract raw infrastructure behind clean, versioned APIs. The course progresses from core Crossplane architecture through provider-kubernetes and provider-helm, into the composition function pipeline (function-go-templating, custom functions), and culminates in a full golden-path Database XRD that exposes connection details as Kubernetes Secrets. Every concept is grounded in real IDP patterns: self-service abstractions, XRD versioning, migration strategies, and the feedback flywheel that makes platform engineering sustainable at scale.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Module 1 — Crossplane Architecture


### Module 02: Module 2 — Managed Resources


### Module 03: Module 3 — Composite Resources & XRDs


### Module 04: Module 4 — Compositions


### Module 05: Module 5 — provider-kubernetes


### Module 06: Module 6 — provider-helm


### Module 07: Module 7 — Composition Functions


### Module 08: Module 8 — Platform API Design


---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Install provider-kubernetes and Configure ProviderConfig | Medium | verifier | 25 min | 20 pts |
| 2 | Object Managed Resource: Sync a ConfigMap | Hard | verifier | 30 min | 25 pts |
| 3 | XRD Claim Binding: Create Your First Composite API | Hard | verifier | 40 min | 30 pts |
| 4 | Patch Labels From Claim to All Composed Resources | Hard | verifier | 35 min | 30 pts |
| 5 | Expose Connection Details as a Kubernetes Secret | Insane | verifier | 50 min | 40 pts |
| 6 | Composition Revision Upgrade: Safe Rollout | Insane | verifier | 45 min | 40 pts |
| 7 | Conditional Resource with function-go-templating | Insane | verifier | 55 min | 40 pts |
| 8 | Golden Path Database XRD: Full Platform API | Hard | verifier | 50 min | 35 pts |

### Challenge Objectives

**1. Install provider-kubernetes and Configure ProviderConfig:** Install Crossplane into the kind-dojo cluster, then install provider-kubernetes and create an in-cluster ProviderConfig so the provider is Healthy and ready to manage Kubernetes resources.
**2. Object Managed Resource: Sync a ConfigMap:** Create an Object managed resource (provider-kubernetes) that manages a ConfigMap in the dojo-crossplane namespace. Verify the Object is Synced and the ConfigMap was created.
**3. XRD Claim Binding: Create Your First Composite API:** Define an XRD with a claim kind, write a Composition that creates an Object, and submit a claim. Verify the claim is bound to a composite resource.
**4. Patch Labels From Claim to All Composed Resources:** Write a Composition that propagates a label from the claim (spec.team) onto all composed Objects using patch-and-transform. Verify every composed resource carries the label.
**5. Expose Connection Details as a Kubernetes Secret:** Create a Composition that surfaces a connection detail (endpoint URL) as a Kubernetes Secret in the claim namespace. Verify the Secret exists with the correct key and value.
**6. Composition Revision Upgrade: Safe Rollout:** setup.sh deploys a Composition at revision 1 with compositionUpdatePolicy: Manual. Add a new label to the Composition and update the XR to use the new revision. Verify the XR references revision 2.
**7. Conditional Resource with function-go-templating:** Replace a static Composition step with function-go-templating to conditionally create an extra ConfigMap only when the claim's spec.enableDebug is true. Verify the extra resource exists only when the flag is set.
**8. Golden Path Database XRD: Full Platform API:** Build a complete Database XRD that provisions a ConfigMap and a Secret representing a DB, exposes connection details, and verifies the claim is Ready with all three resources present.

---

## Suggested Learning Order

```
Module 1: Module 1 — Crossplane Architecture
  ↓
Module 2: Module 2 — Managed Resources
  ↓
Module 3: Module 3 — Composite Resources & XRDs
  ↓
Module 4: Module 4 — Compositions
  ↓
Module 5: Module 5 — provider-kubernetes
  ↓
Module 6: Module 6 — provider-helm
  ↓
Module 7: Module 7 — Composition Functions
  ↓
Module 8: Module 8 — Platform API Design
  ↓
Challenge 1: Install provider-kubernetes and Configure ProviderConfig
  ↓
Challenge 2: Object Managed Resource: Sync a ConfigMap
  ↓
Challenge 3: XRD Claim Binding: Create Your First Composite API
  ↓
Challenge 4: Patch Labels From Claim to All Composed Resources
  ↓
Challenge 5: Expose Connection Details as a Kubernetes Secret
  ↓
Challenge 6: Composition Revision Upgrade: Safe Rollout
  ↓
Challenge 7: Conditional Resource with function-go-templating
  ↓
Challenge 8: Golden Path Database XRD: Full Platform API
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
