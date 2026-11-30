# Permission Policy — Restrict Catalog Delete

The Backstage permission framework controls what authenticated users can do. Without a policy, all actions are allowed by default. This challenge requires you to register a custom permission policy that restricts catalog entity deletion to entity owners only.

The setup deploys Backstage in a `dojo-backstage` namespace in your local kind cluster. Your task is to create a Kubernetes ConfigMap containing a permission policy plugin registration, and patch the Backstage deployment to use it.

## Mission

1. Run `bash setup.sh` — deploys Backstage in kind cluster (`dojo-backstage` namespace)
2. Wait for the pod to be Running: `kubectl get pods -n dojo-backstage`
3. Create a ConfigMap `dojo-permission-policy` in `dojo-backstage` namespace with:
   - Key `policy-registration.txt` containing the string `ownership-policy-registered`
   - Label `dojo.backstage.io/policy: ownership`
4. Patch the Backstage deployment to add an environment variable `BACKSTAGE_PERMISSION_POLICY=ownership` to the backstage container
5. Run `bash verify.sh`

## Why This Matters

Default Backstage has no permission controls — any user can delete any entity. The permission framework is essential for production portals where you do not want one team accidentally deleting another team's services. The `PermissionPolicy` class (covered in Module 06) is what you register in TypeScript; this challenge simulates that registration in a K8s-native way.

## Cluster Requirement

Requires a running kind cluster. If you don't have one:
```bash
kind create cluster --name dojo
kubectl cluster-info --context kind-dojo
```
