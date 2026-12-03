# Go for Cloud-Native — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Some programming experience, Go toolchain (1.22+), Docker + kind for the operator deploy challenge, Courses 1 & 9 help for the operator parts  
> **Topics:** go, golang, operators, kubebuilder, controller-runtime, concurrency

---

## About This Course

Go as the language of the cloud-native world: types/slices/maps/interfaces, goroutines & channels & the concurrency model, errors, modules & tooling — then the Kubernetes client-go / controller-runtime stack, culminating in building, testing and deploying your own CRD + controller (operator) with kubebuilder. Each step is go-test-judged; the finale deploys to a kind cluster.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Go Fundamentals for Cloud-Native

> **Module 01 · Course 22** — Every Kubernetes operator, controller, and cloud-native CLI is written in Go. Before you wire informers or speak to the API server, you need to own the parts of the language that will trip you up in production: pointers, slices, interfaces, zero values, and the corner of the stdlib you'll actually reach for.

### Module 02: Concurrency: Goroutines & Channels

> **Module 02 · Course 22** — Goroutines are cheap, but "cheap" does not mean "free." A production controller leaks goroutines on context cancellation, a handler deadlocks under load, and a concurrent map write panics in a race the test suite never caught. This module builds the mental model for writing Go concurrency correctly — not just quickly.

### Module 03: Errors, Modules & Tooling

> **Module 03 · Course 22** — Go's error handling is honest to the point of being verbose, and that honesty is exactly what makes large codebases maintainable. This module covers the error model precisely — sentinel errors, typed errors, wrapping, the ways engineers accidentally discard failure information — along with the module system and the tooling layer that keeps quality high without relying on discipline alone.

### Module 04: client-go & controller-runtime

> **Module 04 · Course 22** — The Kubernetes API is a declarative state machine, and Go is its native language. `client-go` is the library that speaks to the API server; `controller-runtime` wraps it into a reconcile loop. By the end of this module you will understand the reconcile model deeply enough to avoid the two production-breaker bugs: stale cache reads leading to wrong decisions, and hot reconcile loops overwhelming the API server.

### Module 05: Building an Operator with Kubebuilder

> **Module 05 · Course 22** — A Deployment gives you "N replicas of this pod." A StatefulSet gives you ordered, stable-identity pods with PVCs. When neither pattern fits your domain object — a database cluster, a certificate lifecycle, a tenant provisioning workflow — you write an Operator: a controller that watches a custom resource and drives the world toward whatever that resource declares. Kubebuilder turns the blank-page problem into generated scaffolding where you fill in the logic.

### Module 06: Testing Go & Controllers

> **Module 06 · Course 22** — "It works on my machine" doesn't survive a merge queue. This module covers three concentric layers of controller testing: table-driven unit tests for pure functions, fake-client tests for the reconciler without a running cluster, and envtest for a real API server started in-process. Each layer catches a different class of bug; knowing which to reach for saves hours of debugging.

### Module 07: Packaging & Deploying the Operator

> **Module 07 · Course 22** — A reconciler that only runs via `make run` on your laptop is a script. This module packages the controller into a minimal, secure container image, writes the RBAC manifests it needs to function, and gets it running inside the kind cluster. Then it wraps everything in Kustomize and a Helm chart so you can hand it to a team, not just a machine.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Go Fundamentals: WordFreq + Generics | Medium | verifier | 30 min | 20 pts |
| 2 | Bounded Worker Pool | Hard | verifier | 45 min | 30 pts |
| 3 | Interfaces and Sentinel Errors | Medium | verifier | 35 min | 25 pts |
| 4 | Reconcile Logic | Hard | verifier | 50 min | 30 pts |
| 5 | Informer + Workqueue | Hard | verifier | 45 min | 30 pts |
| 6 | Ship the Operator | Hard | verifier | 40 min | 35 pts |

### Challenge Objectives

**1. Go Fundamentals: WordFreq + Generics:** Implement a word-frequency counter and two generic higher-order functions (Map, Filter) that pass a hidden go-test harness including edge cases.
**2. Bounded Worker Pool:** Implement a bounded goroutine worker pool that is provably race-free under go test -race, processes every job exactly once, and closes the results channel on completion.
**3. Interfaces and Sentinel Errors:** Implement a Store interface with MemoryStore and PrefixStore backends, and ensure errors.Is(err, ErrNotFound) works correctly through wrapping.
**4. Reconcile Logic:** Implement a pure reconcile function that uses a fake controller-runtime client to ensure a Deployment exists for each Widget CR with the correct replica count, idempotently.
**5. Informer + Workqueue:** Wire a rate-limited workqueue to an informer's event handlers so each unique object key is deduplicated and drained by a process loop — without a live cluster.
**6. Ship the Operator:** Build a minimal Widget operator image, load it into the dojo kind cluster, apply CRD + RBAC + manager Deployment, and prove the CRD is Established and the controller is running.

---

## Suggested Learning Order

```
Module 1: Go Fundamentals for Cloud-Native
  ↓
Module 2: Concurrency: Goroutines & Channels
  ↓
Module 3: Errors, Modules & Tooling
  ↓
Module 4: client-go & controller-runtime
  ↓
Module 5: Building an Operator with Kubebuilder
  ↓
Module 6: Testing Go & Controllers
  ↓
Module 7: Packaging & Deploying the Operator
  ↓
Challenge 1: Go Fundamentals: WordFreq + Generics
  ↓
Challenge 2: Bounded Worker Pool
  ↓
Challenge 3: Interfaces and Sentinel Errors
  ↓
Challenge 4: Reconcile Logic
  ↓
Challenge 5: Informer + Workqueue
  ↓
Challenge 6: Ship the Operator
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
