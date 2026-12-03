# Cert Prep: CKA · CKAD · CKS — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 10–14 h core (+ weeks of timed practice for the real exams)  
> **Prerequisites:** Course 1 (CKAD/CKA base), Courses 2 & 5 help for CKA topics; Course 3 for CKS, A running kind cluster  
> **Topics:** cka, ckad, cks, exam, drills

---

## About This Course

Timed, task-style drills mapped to the official CKA, CKAD and CKS curricula: kubectl speed, imperative generators, fixing broken clusters against the clock, and a sequenced study roadmap toward each exam.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The CKA / CKAD / CKS Roadmap & kubectl Speed Drills

> **Module 01 · Course 04** — The CNCF certs aren't knowledge quizzes; they're *performance* exams. You get a live terminal, a stopwatch, and tasks that each want a working object in the cluster. People who already run Kubernetes at work still fail them — not because they don't know the concepts, but because they type too slowly, hunt for YAML field names, and burn minutes they didn't have. This module fixes the speed problem and lays out a sane order to take the three exams.

### Module 02: CKAD: Workloads & Configuration

> **Module 02 · Course 04** — This is the heart of the CKAD, and the part of the exam where raw speed converts directly into points. Almost every CKAD task reduces to *"put a correctly-shaped workload on a healthy cluster"* — a Deployment with the right probes, a Job with the right completion semantics, a Pod with an init container, a container wired to a ConfigMap and a Secret with exactly the right keys. None of it is conceptually hard for someone who ships to Kubernetes daily. All of it is a race between you and the clock.

### Module 03: CKA: Cluster Architecture, Nodes & etcd

> **Module 03 · Course 04** — CKAD puts correct apps onto a healthy cluster. CKA is about the cluster *itself*: the control-plane components that make it work, the nodes that run the workloads, and the datastore that remembers all of it. This is the heaviest-weighted ground on the CKA — Cluster Architecture, Installation & Config is 25% and Troubleshooting is 30%, and the two overlap heavily, because most CKA troubleshooting is "a control-plane component or a node is broken, fix it." If you can snapshot and restore etcd, drain and upgrade a node, and repair a kubelet or a static pod that won't start, you've covered the majority of the exam's points.

### Module 04: CKA: Services & Networking

> **Module 04 · Course 04** — Networking is ~20% of the CKA and the single most common place people lose time. The exam doesn't ask you to *explain* kube-proxy; it asks you to make traffic reach a pod and to fix it when it doesn't. This module is drill-oriented.

### Module 05: CKA: Storage

> **Module 05 · Course 04** — Storage tasks are short but trip people on one thing: *binding*. A pod waits for a PVC, a PVC waits for a PV (or a StorageClass to make one). If any link in that chain is wrong, the pod sits `Pending` forever. Learn to read the chain backwards.

### Module 06: CKS: Security Essentials

> **Module 06 · Course 04** — CKS assumes you already have the CKA. It's about *locking down* a working cluster, and it's heavily time-pressured and practical. This module is the hardening checklist the exam (and real production) rewards. Each item maps to a Course-01 or Course-03 challenge where you did it hands-on.

### Module 07: Exam-Day Strategy & Practice Plan

> **Module 07 · Course 04** — These exams are 2-hour, hands-on, performance-based tests on a real cluster with a browser terminal. They reward *speed and accuracy under time pressure*, not deep theory. You already know Kubernetes; this module is about not leaving marks on the table.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Imperative Speed Run | Easy | verifier | 5 min | 15 pts |
| 2 | Sidecar Speed Run | Medium | verifier | 12 min | 20 pts |
| 3 | Why Won't It Schedule | Medium | verifier | 15 min | 20 pts |
| 5 | Least Privilege, Fast | Medium | verifier | 12 min | 20 pts |
| 6 | Harden the Pod, CKS-Style | Hard | verifier | 15 min | 25 pts |
| 7 | Wire It Up | Easy | verifier | 10 min | 15 pts |

### Challenge Objectives

**1. Imperative Speed Run:** Under a 5-minute exam clock, use only imperative kubectl to create a 3-replica Deployment and expose it with a ClusterIP Service — then prove it with the verifier.
**2. Sidecar Speed Run:** CKAD classic: a Pod with two containers sharing an emptyDir — a writer and a reader. Build it fast under exam pressure, then prove it with the verifier.
**3. Why Won't It Schedule:** A Deployment is stuck Pending and the image is fine. Diagnose the scheduling failure from the Pod's Events and get it Running — a guaranteed CKA category.
**5. Least Privilege, Fast:** Create a ServiceAccount that can read pods but not delete them — a timed RBAC drill. Role, RoleBinding, and the auth can-i check that proves it.
**6. Harden the Pod, CKS-Style:** Take a workload and apply the full CKS securityContext hardening — non-root, no privilege escalation, read-only rootfs, all caps dropped, RuntimeDefault seccomp — and keep it Running.
**7. Wire It Up:** A pure CKAD wiring drill: ConfigMap into env (envFrom), Secret mounted as a volume, one Deployment consuming both. Fast and exact.

---

## Suggested Learning Order

```
Module 1: The CKA / CKAD / CKS Roadmap & kubectl Speed Drills
  ↓
Module 2: CKAD: Workloads & Configuration
  ↓
Module 3: CKA: Cluster Architecture, Nodes & etcd
  ↓
Module 4: CKA: Services & Networking
  ↓
Module 5: CKA: Storage
  ↓
Module 6: CKS: Security Essentials
  ↓
Module 7: Exam-Day Strategy & Practice Plan
  ↓
Challenge 1: Imperative Speed Run
  ↓
Challenge 2: Sidecar Speed Run
  ↓
Challenge 3: Why Won't It Schedule
  ↓
Challenge 5: Least Privilege, Fast
  ↓
Challenge 6: Harden the Pod, CKS-Style
  ↓
Challenge 7: Wire It Up
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
