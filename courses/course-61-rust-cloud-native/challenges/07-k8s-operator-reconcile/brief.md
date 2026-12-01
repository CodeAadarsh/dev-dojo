# Challenge: Kubernetes Operator Reconcile

## Objective

Write a Rust Kubernetes operator using `kube-rs` that:

1. Watches a custom resource `Greeter` (deployed by `setup.sh`)
2. For each `Greeter` instance, creates or updates a `ConfigMap` in the same namespace
3. The ConfigMap name matches the Greeter name; it contains one key `greeting` whose value is `"Hello, <spec.name>!"`

## Setup

```bash
bash ~/.kube-dojo-work/rust-cloud-native/07-k8s-operator-reconcile/setup.sh
```

This deploys the `Greeter` CRD to your current kubectl context and creates a scaffold Rust project.

**Prerequisites:**
- A running Kubernetes cluster (minikube, kind, or k3d)
- `kubectl` configured to access it

## Expected Behavior

When you apply:
```yaml
apiVersion: dojo.example.io/v1alpha1
kind: Greeter
metadata:
  name: alice
  namespace: dojo-operator
spec:
  name: "Alice"
```

Your controller must create:
```yaml
apiVersion: v1
kind: ConfigMap
metadata:
  name: alice
  namespace: dojo-operator
data:
  greeting: "Hello, Alice!"
```

## Running Your Controller

```bash
cd ~/.kube-dojo-work/rust-cloud-native/07-k8s-operator-reconcile
cargo run
```

## Verification

```bash
bash verify.sh
```
