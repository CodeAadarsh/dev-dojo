# Solution: Stuck Finalizer Forensics

## Finding the Flag

The flag is in a Secret in the `dojo-forensics` namespace:

```bash
kubectl get secret forensics-flag -n dojo-forensics -o jsonpath='{.data.flag}' | base64 -d
# Output: KUBE{patch_metadata_finalizers_to_unblock}
```

## Diagnosis Steps

```bash
# 1. Confirm namespace is stuck
kubectl get namespace dojo-forensics -o jsonpath='{.status.phase}'
# Output: Terminating

# 2. Find the Website with the blocking finalizer
kubectl get websites -n dojo-forensics -o jsonpath='{range .items[*]}{.metadata.name}: {.metadata.finalizers}{"\n"}{end}'
# Output: stuck-website: [dojo.io/nonexistent-controller-cleanup]

# 3. See the full picture
kubectl get website stuck-website -n dojo-forensics -o yaml
# Shows: metadata.deletionTimestamp (non-zero) + metadata.finalizers: [dojo.io/nonexistent-controller-cleanup]

# 4. Confirm no controller is handling this finalizer
kubectl get pods -n dojo-operators --selector=app=website-operator 2>/dev/null || echo "No operator running"
```

## Unblock Procedure

```bash
# Option 1: Force-remove finalizer (accepts external resource leak)
kubectl patch website stuck-website -n dojo-forensics \
  -p '{"metadata":{"finalizers":[]}}' --type=merge

# Wait for namespace to complete deletion
kubectl wait --for=delete namespace/dojo-forensics --timeout=60s
```

## Why `--type=merge`

Using `--type=merge` with `'{"metadata":{"finalizers":[]}}'` replaces the finalizers list with an empty list. The API server then proceeds with actual deletion of the Website object. Once the Website is gone, the namespace completes deletion.

Do NOT use `--type=strategic` with finalizers — the strategic merge patch for arrays requires extra directives.

## Post-Mortem Actions

1. Audit: determine what external resource the `dojo.io/nonexistent-controller-cleanup` finalizer was supposed to clean up. Verify it's gone or clean it up manually.
2. Investigate: how did an operator with a non-existent finalizer name get deployed? Was it a naming change that wasn't accompanied by a migration?
3. Prevent: add monitoring for namespaces stuck in Terminating. Add acceptance tests that verify the finalizer removal path works.
