# Internals, Cluster & Repository Management — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 12–16 h  
> **Prerequisites:** Course 1, Comfort with kubectl + docker exec into nodes, Basic etcd/Helm familiarity helps  
> **Topics:** internals, cluster-admin, etcd, registry, helm, scheduler, webhooks

---

## About This Course

Under the hood and in the operator's seat: control-plane architecture, the scheduler, CNI/CRI, etcd internals + backup/restore, API aggregation, CRDs & operators, and admission webhooks — plus the operational craft of cluster lifecycle (kubeadm upgrades, node cordon/drain, multi-cluster contexts) and repository management (container registries, Helm chart repos, and GitOps repo structure). Heavy on debugging real failures.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Control Plane, Up Close

> **Module 01 · Course 05** — You run workloads on Kubernetes every day. Now we open the lid. By the end of this module a `kubectl apply` is no longer magic: you can name every process that touches the request, in order, and you can log into the control-plane "node" and watch those processes as plain containers. This is the difference between someone who files a ticket when the API is slow and someone who runs `etcdctl endpoint status` and knows which member lost quorum.

### Module 02: The Scheduler

> **Module 02 · Course 05** — In the last module you watched the scheduler PATCH `spec.nodeName` onto a `Pending` pod. This module is *how it decides which node*, and — the part that pays your salary at 2 a.m. — why it sometimes decides **nothing** and leaves your pod `Pending` forever. By the end you can read a scheduler's refusal straight out of `kubectl describe pod` Events and name the exact predicate that failed.

### Module 03: CNI & CRI: Networking and the Runtime

> **Module 03 · Course 05** — The scheduler bound the pod to `dojo-worker`. Now the kubelet on that node has to turn a PodSpec into running containers with a working IP. Two pluggable interfaces make that happen: the **CRI** (how the kubelet starts containers) and the **CNI** (how a pod gets onto the network). This module takes you down to `crictl` on the node and into the pod's own network namespace — the layer where `ContainerCreating` either resolves or hangs forever.

### Module 04: etcd: The Cluster's Memory

> **Module 04 · Course 05** — Every object you've ever `kubectl apply`-ed lives in exactly one place: a single, consistent, replicated key-value store called etcd. Lose it without a backup and the cluster is gone — not degraded, *gone*. This module takes you inside `/registry`, shows you the "encrypted at rest is a lie by default" reality, and drills the one operational skill every cluster-admin interview probes: snapshot, restore, defrag.

### Module 05: Extending the API: CRDs, Aggregation & Operators

> **Module 05 · Course 05** — Kubernetes isn't a fixed set of object kinds; it's an API *platform* you extend. The moment you teach the API server a new noun — `Backup`, `KafkaCluster`, `CertificateRequest` — and write a controller that makes that noun *mean* something, you've built an operator. This module covers the two mechanisms for adding APIs (CRDs and aggregation), the controller/reconcile pattern that gives them behavior, and the judgment call of when a CRD beats a ConfigMap.

### Module 06: Admission Control & Webhooks

> **Module 06 · Course 05** — Between "the API server authenticated and authorized your request" and "the object is written to etcd" sits a gauntlet: **admission control**. This is where defaults get injected, sidecars get added, `:latest` gets rejected, and Pod Security gets enforced. It's the most powerful policy surface in Kubernetes — and the one most likely to let *you* brick your own cluster. This module walks the admission chain end to end, then goes deep on the modern, webhook-free option (ValidatingAdmissionPolicy with CEL) and the failure modes that take clusters down.

### Module 07: Cluster Lifecycle & Node Operations

> **Module 07 · Course 05** — You know how the control plane works (Module 01) and how to save its memory (Module 04). Now you run the cluster across *time*: born by `kubeadm`, upgraded version by version, nodes cordoned and drained for maintenance, members added and removed, and — when a region burns down — restored from an etcd snapshot plus a Git repo. This is the operator's seat. The difference between competent and expert here is almost entirely about **sequencing**: upgrade in the wrong order, drain without respecting a PDB, or restore etcd onto a live member, and you turn routine maintenance into a Sev-2.

### Module 08: Repository Management: Registries, Helm & GitOps Repos

> **Module 08 · Course 05** — A cluster is only as trustworthy as the artifacts you feed it. This module covers the three repositories every real deployment pipeline leans on: the **container registry** that holds your images, the **Helm/chart repo** that packages your workloads, and the **Git repo** that declares your cluster's desired state. The competent engineer `docker push`es and `helm install`s. The expert pins by **digest**, knows why a `helm upgrade` wedges into `pending-upgrade` and how to un-wedge it, and structures a GitOps repo so a new environment is a directory, not a rewrite.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Back Up the Brain | Hard | verifier | 30 min | 30 pts |
| 2 | Ban the Latest | Hard | verifier | 25 min | 25 pts |
| 3 | Drain Without Downtime | Medium | verifier | 20 min | 20 pts |
| 4 | Ship From Your Own Registry | Medium | verifier | 20 min | 20 pts |
| 5 | Package It With Helm | Medium | verifier | 20 min | 20 pts |
| 6 | Teach the API a New Word | Hard | verifier | 30 min | 25 pts |

### Challenge Objectives

**1. Back Up the Brain:** Take a verified etcd snapshot from inside the control-plane node and save it to a known path — the one disaster-recovery artifact that stands between you and a rebuild-from-scratch.
**2. Ban the Latest:** Enforce a cluster policy with a built-in ValidatingAdmissionPolicy (CEL) that rejects any Pod or Deployment using a mutable :latest / untagged image — no webhook server, no Gatekeeper, just the API server.
**3. Drain Without Downtime:** A worker needs a kernel patch. Cordon it and drain it so its pods reschedule elsewhere — all without ever dropping the app below its disruption budget — then prove it with the verifier.
**4. Ship From Your Own Registry:** Stand up a local container registry, push your own retagged image into it, and run a Deployment that pulls from localhost:5001 — the full build-tag-push-deploy loop that every private cluster depends on.
**5. Package It With Helm:** Stop shipping hand-edited YAML. Install a real Helm release named 'web' into namespace dojo-helm — from a chart repo or a chart you scaffold — get its pods Ready, then prove it with the verifier.
**6. Teach the API a New Word:** Extend the Kubernetes API itself: define a CustomResourceDefinition for a new kind 'Widget' (group dojo.local) with a schema that requires spec.size, get it Established, then create a Widget custom resource in dojo-crd — and prove it with the verifier.

---

## Suggested Learning Order

```
Module 1: The Control Plane, Up Close
  ↓
Module 2: The Scheduler
  ↓
Module 3: CNI & CRI: Networking and the Runtime
  ↓
Module 4: etcd: The Cluster's Memory
  ↓
Module 5: Extending the API: CRDs, Aggregation & Operators
  ↓
Module 6: Admission Control & Webhooks
  ↓
Module 7: Cluster Lifecycle & Node Operations
  ↓
Module 8: Repository Management: Registries, Helm & GitOps Repos
  ↓
Challenge 1: Back Up the Brain
  ↓
Challenge 2: Ban the Latest
  ↓
Challenge 3: Drain Without Downtime
  ↓
Challenge 4: Ship From Your Own Registry
  ↓
Challenge 5: Package It With Helm
  ↓
Challenge 6: Teach the API a New Word
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
