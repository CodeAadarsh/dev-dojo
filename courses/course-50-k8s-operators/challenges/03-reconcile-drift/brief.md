# Reconcile Drift

A tired SRE manually scaled a critical Deployment to 0 at 3am to "debug" something, then got paged for something else and never scaled it back. The Website CR still declared `replicas: 3` but the Deployment had 0. Kubernetes reported zero unhealthy — the Website object itself showed no problem. No alert fired for 40 minutes until a customer reported the website was down.

Level-triggered controllers fix this automatically. The reconciler does not ask "what changed?" — it asks "does current state match desired state?" Every reconcile call checks the actual Deployment replica count against the Website's declared replicas. If they differ, the reconciler patches the Deployment to match. It doesn't matter how the drift happened (manual scale, node eviction, another controller's interference).

## Context

`setup.sh` creates a Go project where `reconcileDeployment` has a **deliberate bug**: it creates the Deployment if absent, but when the Deployment already exists, it returns `nil` without checking whether the replicas match. Drift is never fixed.

```
// Current broken implementation:
existing Deployment found → return nil  // BUG: doesn't fix drift

// What it should do:
existing Deployment found → compare existing.Spec.Replicas with website.Spec.Replicas
                          → if different: patch existing to desired replicas
                          → if same: return nil (no-op, correct)
```

## Mission

Fix `reconcileDeployment` in `reconciler.go` so it detects and corrects replica drift on every call.

The fix is 10-15 lines. The existing "not found → create" path stays. After that path, add:

```
existing Deployment found?
  → compare desired replicas (from website.Spec.Replicas) with existing (existing.Spec.Replicas)
  → if different: patch using client.MergeFrom(existing.DeepCopy())
  → if same: return nil
```

## Verify Checks

`verify.sh` ships hidden tests and runs `go test ./...`:

| Test | Scenario | Expected |
|------|----------|----------|
| `TestHidden_SelfHealsDrift` | Create Website (3 replicas) → reconcile → manually set Deployment to 1 → reconcile again | Deployment restored to 3 |
| `TestHidden_IdempotentNoSideEffects` | Reconcile 3 times with no changes | No error; Deployment still at 2 replicas |

## Why This Is "Level-Triggered"

The reconciler does not store "the previous state." It computes desired vs observed on every call and closes any gap it finds. This is level-triggered: the control signal is the current level (state), not the edge (the event that caused the state change).

An edge-triggered reconciler would process the diff from the last call. If the controller restarts, it has no memory of the last state and cannot compute the diff. Work is lost. Level-triggered controllers survive restarts safely because every reconcile is a complete, self-contained comparison.

## Prerequisites

```bash
cd ~/.kube-dojo-work/course-50/03-reconcile-drift
go mod tidy
go test ./...  # one test should pass, drift test should fail
```

## Verify

```bash
bash courses/course-50-k8s-operators/challenges/03-reconcile-drift/verify.sh
```
