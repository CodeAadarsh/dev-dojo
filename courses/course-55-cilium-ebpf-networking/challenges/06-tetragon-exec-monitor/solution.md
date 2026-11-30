# Solution — Tetragon Exec Monitor

## Explanation

`security_bprm_check` is the Linux Security Module (LSM) hook that fires before a binary is loaded for execution. It receives a `linux_binprm` struct as its first argument, which contains the binary's path (`filename`). Tetragon's `linux_binprm` type knows how to extract the filename from this struct.

Using the LSM hook (rather than `sys_execve` tracepoint) has two advantages:
1. No race condition: the check runs before the binary is loaded into memory
2. The `Sigkill` action terminates the process before the shell starts

## Working TracingPolicy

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

Apply it:

```bash
kubectl apply -f monitor-bash-exec.yaml
kubectl get tracingpolicy monitor-bash-exec
```

## Trigger and Verify

```bash
# Trigger the hook
kubectl exec -n dojo-cilium tetragon-test -- /bin/bash -c "echo triggered"

# Watch for events in Tetragon logs
kubectl -n kube-system logs ds/tetragon -c tetragon -f | grep '"binary":"/bin/bash"'

# Or use the tetra CLI
kubectl -n kube-system exec ds/tetragon -c tetragon -- \
  tetra getevents -o compact --process bash
```

## Upgrade to Enforcement

Change `action: Post` to `action: Sigkill` to block bash execution:

```yaml
      matchActions:
      - action: Sigkill
```

```bash
# This will be killed before bash starts
kubectl exec -n dojo-cilium tetragon-test -- /bin/bash -c "echo i should not run"
# kubectl exec failed: command terminated with exit code 137 (SIGKILL)
```

## Namespace-Scoped Variant

The challenge uses `TracingPolicy` (cluster-scoped). For production, prefer `TracingPolicyNamespaced` to limit scope:

```yaml
apiVersion: cilium.io/v1alpha1
kind: TracingPolicyNamespaced
metadata:
  name: monitor-bash-exec
  namespace: dojo-cilium   # only applies to pods in this namespace
spec:
  kprobes:
  - call: "security_bprm_check"
    ...
```

## Common Mistakes

**Using `sys_execve` instead of `security_bprm_check`**: `sys_execve` is a syscall; `syscall: true` is required, and the argument types are different (string, not linux_binprm). `security_bprm_check` is more reliable across kernel versions.

**Wrong `syscall` value**: `security_bprm_check` is an LSM hook, not a syscall. Set `syscall: false`.

**Case sensitivity**: `operator: Equal` must be capitalized exactly. Valid operators: `Equal`, `NotEqual`, `Prefix`, `NotPrefix`, `Postfix`, `NotPostfix`, `Mask`, `GreaterThan`, `LessThan`.
