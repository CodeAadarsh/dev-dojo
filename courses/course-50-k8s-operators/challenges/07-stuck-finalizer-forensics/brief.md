# Stuck Finalizer Forensics

It's 2am. PagerDuty fires: "dojo-forensics namespace stuck in Terminating for 90 minutes." The on-call engineer knows what this means. Someone tried to delete the namespace, but something inside has a finalizer and no controller is running to remove it. The namespace cannot complete deletion until all resources inside are deleted, and those resources cannot be deleted because they have finalizers.

This is one of the most common and most disruptive operator bugs in production. Your job is to diagnose the stuck state, identify the problematic finalizer, and find the flag hidden in the cluster.

## Context

`setup.sh` creates the scenario:
- Namespace `dojo-forensics` has been targeted for deletion
- A `Website` object inside the namespace has a finalizer: `dojo.io/nonexistent-controller-cleanup`
- No controller exists to remove this finalizer
- The namespace is stuck in `Terminating`
- The flag is accessible from cluster state

This is a **discovery** challenge — the flag is in the cluster, not printed by a verifier script. Explore the state to find it.

## Mission

1. Confirm the namespace is stuck in `Terminating`
2. Identify which resource has the blocking finalizer and what the finalizer string is
3. Find the flag hidden in the namespace
4. Determine the correct `kubectl patch` command to unblock the namespace

## Diagnostic Paths

**Path 1: Check namespace status**

```bash
kubectl get namespace dojo-forensics -o jsonpath='{.status.phase}'
# Expected: Terminating
```

**Path 2: Find resources with finalizers**

```bash
kubectl get websites -n dojo-forensics -o jsonpath='{range .items[*]}{.metadata.name}: {.metadata.finalizers}{"\n"}{end}'
```

**Path 3: Get the full Website spec**

```bash
kubectl get website stuck-website -n dojo-forensics -o yaml
```

**Path 4: Find the flag**

The flag is stored in a Secret in the namespace. Even though the namespace is Terminating, existing resources can still be read.

```bash
kubectl get secrets -n dojo-forensics
kubectl get secret forensics-flag -n dojo-forensics -o jsonpath='{.data.flag}' | base64 -d
```

## The Unblock Procedure

After finding the flag, unblock the namespace by removing the finalizer:

```bash
# Force-remove the finalizer (run cleanup manually first if the external resource exists)
kubectl patch website stuck-website -n dojo-forensics \
  -p '{"metadata":{"finalizers":[]}}' --type=merge
```

After this, the Website object is deleted, the namespace completes deletion.

**Warning**: removing the finalizer without cleanup means the external resource is leaked. Only do this when you have confirmed the external resource is already gone or you explicitly accept the leak.

## Why This Happens

The lifecycle:
1. Operator adds `dojo.io/nonexistent-controller-cleanup` finalizer to `stuck-website`
2. The operator version that added this finalizer is later removed from the cluster (or the finalizer name was renamed)
3. `kubectl delete namespace dojo-forensics` is issued
4. API server sets DeletionTimestamp on all resources in the namespace
5. The Website has a finalizer → it stays in `Terminating`
6. Namespace cannot complete deletion while any resource inside is non-deleted
7. No controller exists to remove the finalizer → permanent deadlock

## Prevention

1. Always test the finalizer removal path before shipping an operator
2. When renaming a finalizer, run a migration job that updates all existing objects
3. Alert on `kubectl get namespace --field-selector status.phase=Terminating` being non-empty for >10 minutes
