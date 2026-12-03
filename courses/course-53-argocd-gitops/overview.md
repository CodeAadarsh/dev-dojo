# ArgoCD & GitOps at Scale — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 18-24 h  
> **Prerequisites:** kind + kubectl (kind-dojo cluster), Courses 1, 5, 9 for Kubernetes internals context, Familiarity with Helm or Kustomize, Git fundamentals (branching, commits, remotes)  
> **Topics:** gitops, argocd, cd, kubernetes, fleet, applicationset, sealed-secrets, dex, rbac, sync-waves

---

## About This Course

ArgoCD at the depth that matters in production: not how to click the UI, but how the reconciliation loop works under sharding, how ApplicationSets template a fleet of hundreds of clusters from a single manifest, and why sync waves and resource hooks are the difference between a clean rollout and a 3am page. Eight modules drill every architectural layer — from the CNCF GitOps principles and the pull-model reconciler, through App-of-Apps bootstrap, AppProject multitenancy, Sealed Secrets and External Secrets Operator, to fleet-scale shard tuning and notification pipelines. Eight hands-on challenges against a live kind cluster validate each layer: fixing a drifted Application, locking down an AppProject, generating a fleet with the cluster generator, enforcing resource ordering with wave annotations, rotating a Sealed Secret, wiring notifications, decoding a Dex OIDC config, and writing a custom Lua health check. Prerequisites: kind-dojo cluster running, courses 1/5/9 for K8s internals.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Module 1 — GitOps Principles


### Module 02: Module 2 — ArgoCD Architecture


### Module 03: Module 3 — App-of-Apps Pattern


### Module 04: Module 4 — ApplicationSets


### Module 05: Module 5 — Sync Waves & Hooks


### Module 06: Module 6 — RBAC & Multitenancy


### Module 07: Module 7 — Secrets with ArgoCD


### Module 08: Module 8 — Fleet Management at Scale


---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | App Out of Sync | Medium | verifier | 20 min | 30 pts |
| 2 | AppProject Lockdown | Hard | verifier | 30 min | 50 pts |
| 3 | ApplicationSet — Cluster Generator | Hard | verifier | 35 min | 50 pts |
| 4 | Sync Wave Ordering | Hard | verifier | 25 min | 50 pts |
| 5 | Sealed Secret Rotation | Insane | verifier | 40 min | 80 pts |
| 6 | ArgoCD Notifications | Hard | verifier | 30 min | 50 pts |
| 7 | Dex OIDC Discovery | Medium | discovery | 20 min | 30 pts |
| 8 | Custom Resource Health Check | Insane | verifier | 45 min | 80 pts |

### Challenge Objectives

**1. App Out of Sync:** An ArgoCD Application has drifted from its Git source after a manual kubectl patch. Detect the drift, understand what changed, and trigger a sync that restores the Application to Synced+Healthy.
**2. AppProject Lockdown:** Harden an overly permissive AppProject. The current project allows sourcing from any repository and deploying to any namespace on any cluster. Restrict it to a specific repository and destination namespace using AppProject source/destination controls.
**3. ApplicationSet — Cluster Generator:** Create an ApplicationSet using the cluster generator that automatically generates one Application per registered cluster with a specific label. Understand how ArgoCD maps cluster Secrets to ApplicationSet parameters.
**4. Sync Wave Ordering:** A database migration Job must complete before the application Deployment starts, but the resources have no wave annotations — ArgoCD syncs them in arbitrary order. Add correct argocd.argoproj.io/sync-wave annotations to enforce the right ordering.
**5. Sealed Secret Rotation:** Install the Sealed Secrets controller, seal a Kubernetes Secret containing a database password using kubeseal, apply the resulting SealedSecret to the cluster, and verify the controller decrypts it into a native Kubernetes Secret.
**6. ArgoCD Notifications:** Configure ArgoCD Notifications to trigger a Slack-compatible webhook alert when an Application sync fails. Write the trigger condition, the message template, and wire a fake webhook service. Understand the notifications configmap structure.
**7. Dex OIDC Discovery:** ArgoCD's Dex OIDC configuration is embedded in the argocd-cm ConfigMap as a multi-line YAML field. Navigate the ArgoCD system ConfigMaps, understand the Dex static connector structure, and retrieve the flag hidden within the configuration.
**8. Custom Resource Health Check:** ArgoCD defaults all unknown CRD types to Healthy. Write a Lua health check script for a custom DojoApp CRD that maps the .status.phase field to ArgoCD health statuses, and register it in argocd-cm. ArgoCD will use your script on the next reconcile cycle.

---

## Suggested Learning Order

```
Module 1: Module 1 — GitOps Principles
  ↓
Module 2: Module 2 — ArgoCD Architecture
  ↓
Module 3: Module 3 — App-of-Apps Pattern
  ↓
Module 4: Module 4 — ApplicationSets
  ↓
Module 5: Module 5 — Sync Waves & Hooks
  ↓
Module 6: Module 6 — RBAC & Multitenancy
  ↓
Module 7: Module 7 — Secrets with ArgoCD
  ↓
Module 8: Module 8 — Fleet Management at Scale
  ↓
Challenge 1: App Out of Sync
  ↓
Challenge 2: AppProject Lockdown
  ↓
Challenge 3: ApplicationSet — Cluster Generator
  ↓
Challenge 4: Sync Wave Ordering
  ↓
Challenge 5: Sealed Secret Rotation
  ↓
Challenge 6: ArgoCD Notifications
  ↓
Challenge 7: Dex OIDC Discovery
  ↓
Challenge 8: Custom Resource Health Check
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
