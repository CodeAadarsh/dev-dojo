# Challenge 06 — Tetragon Exec Monitor

## Scenario

Tetragon is running on your cluster. Your security team needs to detect (and optionally block) whenever `/bin/bash` is executed inside pods in the `dojo-cilium` namespace. You must write a `TracingPolicy` that:

1. Hooks the `security_bprm_check` LSM function (called before any binary execve loads)
2. Matches on the binary path argument equal to `/bin/bash`
3. Emits an event (Post action — detection, not enforcement)

This is the foundational pattern for runtime shell access detection in production.

## What You'll Learn

- The `TracingPolicy` CRD structure
- `security_bprm_check` as the correct LSM hook for exec monitoring
- `matchArgs` selector with `linux_binprm` type and `Equal` operator
- The difference between `Post` (emit event) and `Sigkill` (enforce) actions
- How Tetragon enriches kernel events with Kubernetes pod metadata

## Setup

```bash
bash setup.sh
```

Setup deploys Tetragon and a test pod that you can use to trigger exec events.

## Task

Write a `TracingPolicy` named `monitor-bash-exec` that:
- Uses `kprobes` with `call: "security_bprm_check"`
- Has `syscall: false` and `return: false`
- Has `args[0]` of type `linux_binprm`
- Has a `selectors` entry with `matchArgs[0]` using `operator: Equal` and `values: ["/bin/bash"]`
- Has `matchActions` with `action: Post`

Apply it and run `verify.sh`.

## Example Structure

```yaml
apiVersion: cilium.io/v1alpha1
kind: TracingPolicy
metadata:
  name: monitor-bash-exec
spec:
  kprobes:
  - call: "security_bprm_check"
    syscall: false
    return: false
    args:
    - index: 0
      type: "linux_binprm"
    selectors:
    - matchArgs:
      - index: 0
        operator: "Equal"
        values:
        - "/bin/bash"
      matchActions:
      - action: Post
```

## Trigger and Observe

```bash
# Trigger an event
kubectl exec -n dojo-cilium tetragon-test -- /bin/bash -c "echo triggered"

# Watch Tetragon events
kubectl -n kube-system logs ds/tetragon -c tetragon -f | grep bash
```
