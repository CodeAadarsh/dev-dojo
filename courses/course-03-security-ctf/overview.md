# Kubernetes Attack & Defend (CTF) — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 12–16 h  
> **Prerequisites:** Course 1, Linux fundamentals & a security mindset, Comfort with RBAC and node/docker access  
> **Topics:** security, ctf, rbac, container-escape, hardening

---

## About This Course

Kubernetes as an attack surface: steal ServiceAccount tokens, escalate via over-broad RBAC, reach exposed kubelet/etcd/dashboards, exfiltrate secrets, and break out of containers — then slam it shut with NetworkPolicy, Pod Security Admission, and Kyverno/OPA policy. CKS-grade offense and defense.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Kubernetes Threat Model & Attacker Toolkit

> **Module 01 · Course 03** — Courses 01–02 taught you to make clusters *survive*. To defend against a real intrusion you have to understand how one is structured: where the trust boundaries are, how a single compromised pod is *supposed* to be contained, and which signals tell a defender the containment failed. This module is the threat map. Everything here exists so you can harden the boundary — you cannot defend a path you cannot see.

### Module 02: RBAC Privilege Escalation

> **Module 02 · Course 03** — Module 01 drew the escalation chain and the first challenge walked you across its first link: a mounted token that read a Secret. That Secret-read happened because of **RBAC** — the authorization layer that decides what a credential can do once the API server has authenticated it. This module goes deep on the single most common way a limited credential becomes `cluster-admin`: not a kernel bug, not a CVE, but RBAC doing exactly what it was told. You'll learn the three verbs that make RBAC self-referential (`escalate`, `bind`, `impersonate`), how a wildcard grant quietly includes them, and how to enumerate your own effective permissions — the one recon skill that doubles as your best audit.

### Module 03: Exposed Kubelet & API Surfaces

> **Module 03 · Course 03** — Module 02 was about escalating *inside* the API server's authorization: a credential that RBAC trusted too much. This module is about the surfaces that let a caller **skip the API server entirely**. The kubelet on every node speaks its own HTTP API on `:10250` — it can `exec` into pods, stream logs, and list everything running on that node, and if it's configured to trust anonymous callers, none of that goes through RBAC. You'll map the kubelet's API, trace the API server's own authentication chain, and internalize the sentence this whole course keeps returning to: **node access is cluster access.**

### Module 04: Secrets & etcd Exfiltration

> **Module 04 · Course 03** — Module 01 drew the escalation chain and the first challenge walked the pod-to-cluster link. This module stops on the single object teams trust the most and understand the least: the Kubernetes **Secret**. You already store DB passwords and API keys in them at work. The uncomfortable truth is that a default Secret is protected by *access control, not cryptography* — and there are at least four distinct places an attacker (or an audit) can read it. We will read the same credential through every one of them, then close each door.

### Module 05: Container Escapes & Node Compromise

> **Module 05 · Course 03** — Every module so far assumed the blast radius ended at the pod. This one is where that assumption dies. A container is not a security boundary the way a VM is — it is a set of Linux namespaces and cgroups that the kernel will cheerfully hand back the moment a pod spec asks nicely. Here we ask nicely: `privileged`, `hostPath: /`, `hostPID`, `hostNetwork`, `CAP_SYS_ADMIN`. Each one turns "I have a shell in a pod" into "I am root on the node, reading every other tenant's secrets and the node's kubeconfig." Then we install the one admission control that refuses all of it: Pod Security Admission `restricted`.

### Module 06: Lateral Movement & the Flat Network

> **Module 06 · Course 03** — Earlier modules landed you *inside* one pod and showed how a mounted token and loose RBAC climb the trust boundaries *outward* to the cluster. This module climbs *sideways*. By default every pod in a Kubernetes cluster can talk to every other pod, every internal Service, the kubelet, and often the node metadata endpoint — with nothing in the way. That flatness is what turns a single compromised pod into a beachhead for the whole cluster. You will enumerate that reachability the way an intruder does, pivot through a compromised pod with `netshoot`, and then shut the door with `NetworkPolicy` — including the one caveat that silently makes your policies do nothing on a stock kind cluster.

### Module 07: Defense in Depth: Hardening Checklist

> **Module 07 · Course 03** — Every challenge in this course exploited exactly one missing control: an automounted token, an over-broad Role, a flat network with no policy. This module stops looking at single controls and assembles them into a *stack*. Defense in depth means no single misconfiguration is catastrophic, because the next layer catches the climb. You'll walk each layer of the stack with the concrete Kubernetes primitive that implements it, then collapse it all into one consolidated hardening checklist you can run against a real cluster — and finish on the skill that separates people who *talk* about hardening from people who *ship* it: debugging a hardened pod that won't start, without re-opening the hole you just closed.

---

## Challenges

This course has **7 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Stolen ServiceAccount Token | Hard | discovery | 30 min | 30 pts |
| 2 | Bind Thyself Admin | Hard | discovery | 30 min | 30 pts |
| 3 | Straight From etcd | Hard | discovery | 30 min | 30 pts |
| 4 | Keys to the Kingdom | Hard | discovery | 35 min | 35 pts |
| 5 | Pivot Through the Pod | Hard | discovery | 25 min | 30 pts |
| 6 | Shut the Flat Network | Hard | verifier | 30 min | 25 pts |
| 7 | Restricted By Default | Hard | verifier | 30 min | 25 pts |

### Challenge Objectives

**1. Stolen ServiceAccount Token:** You have a shell in a pod. Use its mounted ServiceAccount token to authenticate to the API server by hand and read a Secret the SA was granted too much access to — then recover the flag.
**2. Bind Thyself Admin:** A ServiceAccount that cannot read Secrets was handed the `bind` verb and `create rolebindings`. Stand in its shoes, grant yourself secret-read with a single RoleBinding, and read the flag — then learn why `bind`/`escalate` are RBAC's loaded guns.
**3. Straight From etcd:** Skip the API server and its RBAC entirely. From the control-plane node, read a Secret's plaintext straight out of etcd with etcdctl — then learn why encryption-at-rest is the only control that stops you.
**4. Keys to the Kingdom:** You have a shell in a pod that mounts the node's root filesystem. Steal the node's cluster-admin kubeconfig off that filesystem and use it to read a flag Secret in a locked-down namespace your pod's own ServiceAccount can't touch.
**5. Pivot Through the Pod:** From a compromised foothold pod, pivot across the flat pod network to an internal-only API that trusted nobody could reach it — capture its flag, then shut the door with a default-deny NetworkPolicy.
**6. Shut the Flat Network:** A namespace with a flat, allow-all pod network is one compromised pod away from full lateral movement. Lock it down: apply a default-deny-ingress policy, then an allow policy that lets only role=frontend reach backend:80 — and prove both policy objects exist with the verifier.
**7. Restricted By Default:** A legacy workload runs as root with every capability and no seccomp filter — the exact shape the Course 03 container-escape challenge exploited. Turn on Pod Security Admission's `restricted` profile for the namespace AND bring the workload into compliance, then prove both with the verifier.

---

## Suggested Learning Order

```
Module 1: The Kubernetes Threat Model & Attacker Toolkit
  ↓
Module 2: RBAC Privilege Escalation
  ↓
Module 3: Exposed Kubelet & API Surfaces
  ↓
Module 4: Secrets & etcd Exfiltration
  ↓
Module 5: Container Escapes & Node Compromise
  ↓
Module 6: Lateral Movement & the Flat Network
  ↓
Module 7: Defense in Depth: Hardening Checklist
  ↓
Challenge 1: Stolen ServiceAccount Token
  ↓
Challenge 2: Bind Thyself Admin
  ↓
Challenge 3: Straight From etcd
  ↓
Challenge 4: Keys to the Kingdom
  ↓
Challenge 5: Pivot Through the Pod
  ↓
Challenge 6: Shut the Flat Network
  ↓
Challenge 7: Restricted By Default
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
