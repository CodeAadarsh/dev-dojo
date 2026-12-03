# Module 1 — GitOps Principles

## The Four CNCF GitOps Principles

The CNCF OpenGitOps working group defines GitOps by four properties, not by tooling:

**1. Declarative**  
The entire desired state of the system is described declaratively. Kubernetes manifests, Helm values, Kustomize overlays — all of it is a description of what should exist, never a sequence of imperative commands. The system derives its current state by applying the declaration, not by executing a playbook.

**2. Versioned and Immutable**  
Desired state lives in a version-controlled store (a Git repository). Every change is a commit. Every commit is addressable by SHA. Rolling back is a revert — not an undo button that might miss side effects. The store is append-only; history is never rewritten on main.

**3. Pulled Automatically**  
Software agents pull the desired state from the store and apply it to the managed system. The cluster reaches out to Git — Git never pushes into the cluster. This is the fundamental security boundary: the cluster needs outbound HTTPS to your Git host, nothing needs inbound access to the cluster API server.

**4. Continuously Reconciled**  
Agents continuously compare desired state (Git) with actual state (cluster). When they diverge, the agent closes the gap. The reconciliation loop runs on a schedule (ArgoCD default: 3 minutes) and also on webhook events when a commit lands.

## Desired State vs. Actual State

The gap between desired and actual is called **drift**. Drift sources:

| Source | Example |
|--------|---------|
| Manual `kubectl patch` | Ops team hotfixes a resource limit in production |
| Autoscaler | HPA changes replica count outside GitOps |
| Admission webhook mutation | A mutating webhook injects a sidecar not in Git |
| Cascading resource | A controller creates a child resource with no Git representation |

ArgoCD models drift at the resource level. Each resource in a managed Application has a sync status: `Synced`, `OutOfSync`, or `Unknown`. The Application roll-up status is `Synced` only when every resource matches Git.

## The Reconciliation Loop in Detail

ArgoCD's Application Controller runs a tight loop per Application:

```
1. Repo Server: Clone/fetch target revision from Git
2. Repo Server: Render manifests (Helm template, kustomize build, plain YAML)
3. Application Controller: Call Kubernetes API to list live resources
4. Application Controller: Diff desired (rendered) vs. actual (live)
5. If diff != empty → set Application.status.sync.status = OutOfSync
6. If sync policy = automated → enqueue sync operation
7. Health assessment: evaluate each resource health using built-in + custom Lua checks
8. Roll-up health status to Application.status.health.status
9. Sleep until next refresh interval or webhook wakeup
```

The diff engine is a three-way merge: base (last-applied annotation) vs. desired (Git) vs. live (cluster). This prevents ArgoCD from stomping fields added by controllers (like `clusterIP` on a Service).

## Pull vs. Push: Why Pull Wins in Production

Push-based CD (Jenkins pushing to clusters) requires:
- The CD system to hold cluster credentials
- Network access from CI to every cluster
- Trust that the CI system is not compromised

Pull-based CD (ArgoCD) requires:
- The cluster to hold Git credentials (read-only deploy key)
- No inbound access to the cluster
- If ArgoCD is compromised, the blast radius is limited to that cluster's read-only Git access

At fleet scale (50+ clusters), pull-based CD means you do not manage 50 sets of cluster credentials in your CI system. Each cluster manages its own relationship with Git.

## Drift Detection Internals

ArgoCD runs two independent clocks:

**Refresh interval** (default 3 min): Fetch Git HEAD, re-render manifests, diff with live cluster, update Application status. This happens even with no code changes — it catches cluster-side drift.

**Hard refresh** (manual or via `argocd app get --refresh`): Invalidates the Repo Server manifest cache and forces a full re-render. Use when a Helm chart has upstream changes that the cache hasn't picked up.

**Self-heal** (optional, per-Application): When enabled, any cluster-side drift triggers an immediate sync, not just a status update. Use carefully — it can fight with operators that legitimately mutate resources.

## Comparison: Sync Status vs. Health Status

These are orthogonal:

| Scenario | Sync | Health |
|----------|------|--------|
| All manifests match Git, all Pods running | Synced | Healthy |
| All manifests match Git, Deployment rollout stuck | Synced | Degraded |
| Manifest in Git changed, cluster not updated yet | OutOfSync | Healthy |
| Manual drift + Pod crashlooping | OutOfSync | Degraded |

A Synced+Degraded app means your Git is authoritative but the app itself is broken. An OutOfSync+Healthy app is common right after a commit lands before the next reconcile cycle.

## Practical Implications for Platform Teams

- Never `kubectl apply` directly to a GitOps-managed cluster without a Git commit to back it up. The next reconcile will undo your change.
- Use `argocd app diff` before `argocd app sync` to preview what the reconciler will do.
- Track drift rate as a platform metric. High drift rate = either your teams are bypassing GitOps or your Helm charts have values overrides not committed to Git.
- The `argocd.argoproj.io/managed-by` label on namespaces restricts which Applications can touch which namespaces — a critical multitenancy control covered in Module 6.

## Debugging GitOps Drift

ArgoCD reports sync and health status separately; most production issues stem from one of these being non-obvious.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Application stuck `OutOfSync` after commit | Repo Server cache not invalidated; using a mutable tag like `HEAD` on a Helm OCI chart | Run `argocd app get --refresh <app>` to force a hard refresh |
| `OutOfSync` but nothing changed in Git | An in-cluster controller is mutating a managed resource (e.g., HPA changing `spec.replicas`) | Add `ignoreDifferences` for the auto-managed field |
| Application shows `Synced` but Pods are crashlooping | Health check passes for the Deployment object but the rollout is stuck | Check `app.status.health.status`; `Synced` and `Degraded` can coexist |
| Reconcile loop never fires after a commit | Webhook delivery failing (GitHub can't reach ArgoCD API Server); falling back to 3-minute poll | Check webhook delivery logs in GitHub; verify ArgoCD API Server ingress |
| `argocd app diff` shows no diff but app is `OutOfSync` | Three-way diff base (`last-applied-configuration` annotation) is missing or corrupted | Run `argocd app sync --force` to reset the base annotation |
| Drift reappears immediately after sync | `selfHeal: true` is fighting an operator that legitimately mutates the resource | Disable `selfHeal` for that resource or add `ignoreDifferences` |
| `argocd app sync` hangs at "synchronizing" | A wave-ordered resource is stuck `Progressing`; next wave never starts | Inspect the stalled resource with `kubectl describe`; check events in its namespace |

### Diagnose each

```bash
# Is drift coming from the cluster side or Git side?
argocd app diff <app-name> --hard-refresh

# Which resources are OutOfSync?
argocd app resources <app-name> --orphaned=false | grep OutOfSync

# What is the reconciliation loop doing right now?
kubectl logs -n argocd deployment/argocd-application-controller \
  | grep -E "reconciling|Reconciled|error" | tail -20

# Check webhook delivery history in ArgoCD
kubectl logs -n argocd deployment/argocd-server | grep webhook | tail -20
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the four CNCF GitOps principles in order and explain what each prevents in practice.
2. Explain why pull-based CD is safer than push-based CD at a fleet of 50 clusters.
3. Describe three distinct real-world sources of drift and which one ArgoCD's self-heal cannot fix.
4. Explain what a three-way merge is and why ArgoCD uses it instead of a two-way diff.
5. Given an Application that is `Synced` but `Degraded`, describe two different root causes and how you'd distinguish them.
6. Explain the difference between a regular refresh and a hard refresh, and name the scenario that requires a hard refresh.
7. Explain what the `argocd.argoproj.io/managed-by` label on a namespace does and why it matters for multitenancy.
8. Explain when `selfHeal: true` is dangerous and give a concrete example of a resource it would fight.
9. Without using the ArgoCD UI, determine the drift rate for all Applications using only `kubectl` commands.

➡ Next: Module 2 — ArgoCD Architecture
