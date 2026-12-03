# Kubernetes Ops + Security — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 15–20 h  
> **Prerequisites:** Start here — the entry course, Docker & container basics, Basic kubectl usage  
> **Topics:** kubernetes, docker, argocd, security, sre

---

## About This Course

The balanced track: run production workloads AND attack/defend them. Docker deep-dive, the kind lab, Deployments & probes, Services & Ingress, config & secrets, RBAC, GitOps with ArgoCD, and observability — with a security thread (secret extraction, RBAC abuse, hardening) woven through every module.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Setting Up Your Dojo — kind + kubectl Mastery

> **Module 01 · Course 01** — Before you can break or defend a cluster, you need one you can throw away and rebuild in 60 seconds. That's `kind`. This module gets your lab running and sharpens the one tool you'll live inside for the rest of this course: `kubectl`.

### Module 02: Docker Deep-Dive for Kubernetes

> **Module 02 · Course 01** — Kubernetes schedules *containers*, but it never builds them. The thing it runs is an **OCI image**, and most "mysterious" pod behaviour — slow pulls, bloated nodes, `ImagePullBackOff`, a cluster that won't run the image you just built — is really an image problem wearing a Kubernetes costume. This module makes you fluent in the layer below the Pod.

### Module 03: Pods, Deployments & the Reconciliation Loop

> **Module 03 · Course 01** — The single idea that makes Kubernetes *Kubernetes* is the **reconciliation loop**: you declare desired state, controllers continuously drive observed state toward it, forever. Everything else — Deployments, rollouts, self-healing, the three probes — is a consequence of that loop. Get the loop in your bones and the rest stops being magic.

### Module 04: Services, DNS & Ingress

> **Module 04 · Course 01** — A pod IP is a lie you can't build on: it changes on every reschedule. Everything about reaching a workload — Services, kube-proxy, Endpoints, CoreDNS, Ingress — exists to put a *stable* name and address in front of a fleet of mortal pods. This module is about how that machinery actually works, so that when traffic doesn't flow you can reason about *which layer* broke instead of guessing.

### Module 05: Config & Secrets Done Right

> **Module 05 · Course 01** — Configuration is where "works on my cluster" goes to die. Hardcode it and you can't promote an image across environments; mishandle it and you leak credentials into logs, crash dumps, and etcd. This module is about injecting config and secrets *correctly* — which mount type, which immutability guarantee, and the hard truth that a Kubernetes Secret is not encrypted until you make it so.

### Module 06: RBAC & ServiceAccounts

> **Module 06 · Course 01** — Authentication asks *"who are you?"*. Authorization asks *"are you allowed to do that?"*. Kubernetes RBAC is the second question, and it's where most real clusters quietly leak privilege. This module is about reasoning through RBAC precisely enough to grant exactly what's needed and catch the over-grants before an auditor (or an attacker) does.

### Module 07: GitOps with ArgoCD

> **Module 07 · Course 01** — `kubectl apply` by hand is how clusters drift. You run a one-off patch at 2am during an incident, forget to commit it, and now the live state and the repo disagree — silently, until the next deploy stomps your fix or resurrects a bug. GitOps closes that loop: Git is the single source of truth, and a controller continuously reconciles the cluster to match it. You operate ArgoCD at work; this module is about reasoning precisely about *what reconciliation actually does* and where it bites.

### Module 08: Observability: Logs, Metrics & the LGTM Stack

> **Module 08 · Course 01** — You run a 100GB+/day LGTM pipeline at work, so this module skips the "what is a metric" tour and goes where it actually gets hard: the data models that make PromQL queries cheap or ruinous, the cardinality math behind the bill, and why most "observability" setups collapse at scale into expensive log search. The goal is to reason about the three signals — logs, metrics, traces — as distinct data shapes with distinct economics.

---

## Challenges

This course has **18 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Make It Survive | Medium | verifier | 25 min | 25 pts |
| 2 | base64 Is Not Encryption | Easy | discovery | 15 min | 15 pts |
| 3 | Probe the Depths | Medium | verifier | 20 min | 20 pts |
| 4 | Expose Me | Medium | verifier | 20 min | 20 pts |
| 5 | The Over-Privileged Account | Hard | discovery | 30 min | 30 pts |
| 6 | ConfigMap Gone Wrong | Easy | verifier | 15 min | 15 pts |
| 7 | GitOps or It Didn't Happen | Hard | verifier | 30 min | 30 pts |
| 8 | Drift Detective | Hard | verifier | 30 min | 30 pts |
| 9 | Who Can Read Secrets? | Hard | discovery | 25 min | 25 pts |
| 10 | Resource Starvation | Medium | verifier | 25 min | 20 pts |
| 11 | NetworkPolicy Lockdown | Hard | verifier | 30 min | 25 pts |
| 12 | State That Survives | Medium | verifier | 25 min | 20 pts |
| 13 | Pin the Pod | Medium | verifier | 20 min | 20 pts |
| 14 | Batch It | Easy | verifier | 15 min | 15 pts |
| 15 | Lock the Namespace | Medium | verifier | 25 min | 20 pts |
| 16 | The CrashLoop Mystery | Medium | verifier | 20 min | 20 pts |
| 17 | No Endpoints, No Service | Medium | verifier | 20 min | 20 pts |
| 18 | Escape the Box | Hard | discovery | 30 min | 30 pts |

### Challenge Objectives

**1. Make It Survive:** Turn a fragile single-replica Deployment into a production-resilient one that survives rollouts and node drains — then prove it with the verifier.
**2. base64 Is Not Encryption:** A billing service was shipped with its credentials in a Kubernetes Secret. Prove why that's not as safe as the team thinks — extract the hidden flag from the cluster.
**3. Probe the Depths:** A probe-less Deployment looks healthy but lies to the control plane. Add a correct readinessProbe and livenessProbe without tipping it into a crashloop — then prove it with the verifier.
**4. Expose Me:** A Deployment is running but unreachable — it has no Service. Give it a ClusterIP that actually routes to ready pods, then prove it with the verifier.
**5. The Over-Privileged Account:** A CI ServiceAccount was bound to a ClusterRole far broader than its job needs. Discover its real reach, then use it to read a Secret it was never meant to touch.
**6. ConfigMap Gone Wrong:** An nginx pod should serve a custom page from a ConfigMap, but the key and mount don't line up so it serves nothing useful. Fix the wiring until the expected page is served — then prove it with the verifier.
**7. GitOps or It Didn't Happen:** Stand up an Argo CD Application that pulls the guestbook app from Git into dojo-gitops with automated sync — then prove the cluster converged to Git, not to your kubectl history.
**8. Drift Detective:** An Argo CD app has drifted: someone scaled a live resource by hand and the controller isn't fixing it. Diagnose why, then flip on self-heal so the cluster snaps back to Git.
**9. Who Can Read Secrets?:** Three ServiceAccounts, three Secrets, three narrow Roles — and exactly one identity can read the Secret that holds the flag. Enumerate RBAC to find it, then read the flag as that account.
**10. Resource Starvation:** A workload ships with no requests or limits, so the scheduler is flying blind and the pod is first to die under pressure. Give it a QoS class that survives, and make the namespace safe by default — then prove it with the verifier.
**11. NetworkPolicy Lockdown:** The namespace is wide open — every pod can reach every other pod. Impose default-deny-ingress, then allow only role=frontend to reach backend on port 80, and prove it with the verifier.
**12. State That Survives:** A Deployment on emptyDir loses all its data every restart. Convert it to a StatefulSet with volumeClaimTemplates so state lands on a PersistentVolume that outlives the pod — then prove it with the verifier.
**13. Pin the Pod:** An app schedules onto any worker, but it must run only on the tier=gold node. Pin it with required nodeAffinity and prove every pod landed there.
**14. Batch It:** Run a one-shot Job to completion and schedule a recurring CronJob — the run-to-finish half of Kubernetes that Deployments can't express.
**15. Lock the Namespace:** A namespace is running a privileged, root, no-seccomp pod. Enforce the built-in restricted Pod Security Standard on the namespace AND refactor the workload until it runs compliant — then prove it with the verifier.
**16. The CrashLoop Mystery:** A Deployment is stuck in CrashLoopBackOff. Diagnose it with describe → logs → events, fix the real root cause, and prove the pods run clean with the verifier.
**17. No Endpoints, No Service:** A Service returns connection failures even though the pods are healthy. Find why it has zero endpoints, fix the label selector, and prove the Service is backed by real pod IPs.
**18. Escape the Box:** A privileged pod with the host root filesystem mounted is not a container — it's a root shell on the node. Break out, read a file only the node's root can read, and recover the flag.

---

## Suggested Learning Order

```
Module 1: Setting Up Your Dojo — kind + kubectl Mastery
  ↓
Module 2: Docker Deep-Dive for Kubernetes
  ↓
Module 3: Pods, Deployments & the Reconciliation Loop
  ↓
Module 4: Services, DNS & Ingress
  ↓
Module 5: Config & Secrets Done Right
  ↓
Module 6: RBAC & ServiceAccounts
  ↓
Module 7: GitOps with ArgoCD
  ↓
Module 8: Observability: Logs, Metrics & the LGTM Stack
  ↓
Challenge 1: Make It Survive
  ↓
Challenge 2: base64 Is Not Encryption
  ↓
Challenge 3: Probe the Depths
  ↓
Challenge 4: Expose Me
  ↓
Challenge 5: The Over-Privileged Account
  ↓
Challenge 6: ConfigMap Gone Wrong
  ↓
Challenge 7: GitOps or It Didn't Happen
  ↓
Challenge 8: Drift Detective
  ↓
Challenge 9: Who Can Read Secrets?
  ↓
Challenge 10: Resource Starvation
  ↓
Challenge 11: NetworkPolicy Lockdown
  ↓
Challenge 12: State That Survives
  ↓
Challenge 13: Pin the Pod
  ↓
Challenge 14: Batch It
  ↓
Challenge 15: Lock the Namespace
  ↓
Challenge 16: The CrashLoop Mystery
  ↓
Challenge 17: No Endpoints, No Service
  ↓
Challenge 18: Escape the Box
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
