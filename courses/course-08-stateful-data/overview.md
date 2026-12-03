# Stateful Workloads & Data — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 12–16 h  
> **Prerequisites:** Course 1, Comfort with PV/PVC basics  
> **Topics:** statefulset, storage, csi, databases, backup, operators

---

## About This Course

Run data on Kubernetes without losing it: StatefulSets & stable identity, CSI drivers & StorageClasses, PV/PVC lifecycle and reclaim policies, running databases, the operator pattern for stateful systems, and backup / restore / disaster recovery.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: StatefulSets & Stable Identity

> **Module 01 · Course 08** — A Deployment treats every pod as fungible: lose one, get another, same behavior. A StatefulSet says "no, pod-0 is pod-0 forever." That seemingly small contract — stable name, stable storage, stable order — is the entire difference between "I can run postgres" and "I cannot run postgres." This module covers what that contract actually means and exactly where it breaks.

### Module 02: Storage: CSI, PV, PVC & StorageClasses

> **Module 02 · Course 08** — The `volumeClaimTemplates` in the last module asked for a `1Gi ReadWriteOnce` volume and got one. What actually happened? A StorageClass provisioner created a PersistentVolume, a PersistentVolumeClaim bound to it, and a kubelet on the scheduled node mounted it into the container. That four-step binding chain has exactly four places to fail. This module makes each step transparent and gives you the diagnostic playbook for all of them.

### Module 03: Running Databases on Kubernetes

> **Module 03 · Course 08** — The question is not "can you run a database on Kubernetes." You clearly can. The question is "should you, will it stay consistent under pressure, and what breaks first when a node dies without warning." This module covers the full production pattern for running databases well and the failure modes that make experienced operators reach for managed services.

### Module 04: The Operator Pattern for Data

> **Module 04 · Course 08** — A StatefulSet manages Pod identity and ordered rollouts. It has no idea what a Postgres primary is, what a Kafka ISR is, or when it's safe to restart a broker. That gap is what operators fill. This module dissects the operator pattern from first principles and shows you three production-grade implementations.

### Module 05: Backup & Restore

> **Module 05 · Course 08** — The backup that has never been restored is not a backup; it's a feeling. This module covers the mechanics of getting data out of stateful workloads on Kubernetes, and — more importantly — the mechanics of getting it back.

### Module 06: Disaster Recovery & Data Migration

> **Module 06 · Course 08** — DR planning has two failure modes: never tested until a real disaster, and so overengineered it never ships. This module gives you the concrete mechanics — etcd restore, cross-cluster PV migration, zero-downtime schema changes — and the mental model for deciding how much insurance is enough.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Stateful Identity | Medium | verifier | 25 min | 20 pts |
| 2 | Persist Postgres | Hard | verifier | 35 min | 25 pts |
| 3 | Expand a Volume | Medium | verifier | 20 min | 20 pts |
| 4 | Logical Backup Job | Hard | verifier | 30 min | 25 pts |
| 5 | StorageClass: Retain Your Data | Medium | verifier | 20 min | 20 pts |
| 6 | Anti-Affinity Spread for StatefulSets | Hard | verifier | 35 min | 25 pts |

### Challenge Objectives

**1. Stateful Identity:** Deploy a StatefulSet with stable storage and a headless Service so every pod gets a predictable DNS name and its own bound PVC.
**2. Persist Postgres:** Deploy a production-style Postgres instance backed by a PVC, write a row, delete the pod, and prove the data survives the restart.
**3. Expand a Volume:** Expand a Bound PVC from 1Gi to at least 2Gi using the Kubernetes volume-expansion API — no data loss, no downtime.
**4. Logical Backup Job:** Wire a Kubernetes Job to read a data source and write a backup artifact to a PersistentVolumeClaim, then prove the Job completed successfully.
**5. StorageClass: Retain Your Data:** Create a custom StorageClass with Retain reclaim policy and volume expansion enabled, then bind a PVC to it — proving data survives PVC deletion.
**6. Anti-Affinity Spread for StatefulSets:** Add podAntiAffinity to a 3-replica StatefulSet so its pods are spread across multiple nodes, ensuring a single node failure cannot take down the entire cache tier.

---

## Suggested Learning Order

```
Module 1: StatefulSets & Stable Identity
  ↓
Module 2: Storage: CSI, PV, PVC & StorageClasses
  ↓
Module 3: Running Databases on Kubernetes
  ↓
Module 4: The Operator Pattern for Data
  ↓
Module 5: Backup & Restore
  ↓
Module 6: Disaster Recovery & Data Migration
  ↓
Challenge 1: Stateful Identity
  ↓
Challenge 2: Persist Postgres
  ↓
Challenge 3: Expand a Volume
  ↓
Challenge 4: Logical Backup Job
  ↓
Challenge 5: StorageClass: Retain Your Data
  ↓
Challenge 6: Anti-Affinity Spread for StatefulSets
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
