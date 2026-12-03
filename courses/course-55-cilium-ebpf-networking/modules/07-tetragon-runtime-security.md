# Tetragon Runtime Security: Tracing Policies, LSM Hooks, and Process Monitoring

> **Module 07 · Course 55** — Tetragon is Cilium's eBPF-based runtime security component. Unlike Falco (which hooks syscalls via ptrace or eBPF seccomp), Tetragon attaches at kernel function boundaries — LSM hooks, kprobes, and tracepoints — giving it sub-millisecond enforcement with no kernel module required. This module covers TracingPolicy authoring, process execution monitoring, file access control, and LSM enforcement.

---

## Why Tetragon vs Falco

Both Tetragon and Falco monitor runtime behavior, but they differ in architecture:

| Aspect | Falco | Tetragon |
|--------|-------|---------|
| Kernel attachment | Falco eBPF driver or kernel module | eBPF (kprobes, tracepoints, LSM hooks) |
| Enforcement | Detection only (alerts) | Can enforce (kill process, send SIGKILL) |
| Kernel function visibility | Syscall level | Kernel function level |
| K8s integration | Via metadata enrichment | Native pod metadata via BPF maps |
| Latency | Moderate (syscall overhead) | Low (kprobe/LSM hook, no userspace round-trip for detection) |
| Policy language | Falco rule YAML | TracingPolicy CRD |

Tetragon's key differentiator: **in-kernel enforcement**. A TracingPolicy can send `SIGKILL` to a process from inside the BPF program, before the syscall returns. No userspace round-trip means an attacker cannot race the enforcer.

---

## Tetragon Architecture

```
Kernel
  │
  ├── kprobe/kretprobe (function entry/exit)
  ├── tracepoint (syscall events)
  └── LSM hook (security_* functions)
       │
       ▼
  Tetragon BPF programs
       │
       │ perf ring buffer / BPF map
       ▼
  tetragon-agent (DaemonSet)
       │
       ├── K8s metadata enrichment (pod name, namespace, labels)
       ├── Process cache (PID tree)
       ├── Hubble integration (optional)
       └── gRPC export
            │
            ▼
       tetra CLI / export / SIEM
```

The `tetragon-agent` does not make enforcement decisions — the BPF program does. The agent's job is enrichment and export.

---

## Installing Tetragon

```bash
helm repo add cilium https://helm.cilium.io
helm install tetragon cilium/tetragon \
  --namespace kube-system \
  --version 1.2.0 \
  --set tetragon.enabled=true \
  --set tetragon.export.stdout.enabled=true

kubectl -n kube-system rollout status ds/tetragon

# Verify BPF programs are loaded
kubectl -n kube-system exec ds/tetragon -- tetra status
```

---

## TracingPolicy: The Core Abstraction

A `TracingPolicy` (or `TracingPolicyNamespaced`) CRD defines which kernel events to monitor and optionally enforce. It is composed of *kprobe specs* or *tracepoint specs*:

```yaml
apiVersion: cilium.io/v1alpha1
kind: TracingPolicy
metadata:
  name: monitor-exec
spec:
  kprobes:
  - call: "security_bprm_check"    # LSM hook: runs before execve loads the binary
    syscall: false
    return: false
    args:
    - index: 0
      type: "linux_binprm"         # the kernel struct describing the binary
    selectors:
    - matchArgs:
      - index: 0
        operator: Prefix
        values:
        - "/bin/"                  # only binaries under /bin/
      matchActions:
      - action: Sigkill            # kill the process attempting the exec
```

**Key fields:**

- `call`: the kernel function to hook (kprobe, kretprobe) or tracepoint name
- `syscall: true`: the function is a syscall entry point (adds `tgid`/`pid` context)
- `args`: kernel function arguments to extract. Each has an `index` (parameter position) and `type` (Tetragon knows how to decode these kernel types)
- `selectors`: filter conditions; `matchActions` fire only when all conditions match
- `matchActions`: what to do — `Post` (emit event), `Sigkill` (kill process), `Signal` (send arbitrary signal), `Override` (override return value), `FollowFD` (track file descriptors)

---

## Tracing Process Execution

**Monitor all exec events in a namespace:**

```yaml
apiVersion: cilium.io/v1alpha1
kind: TracingPolicyNamespaced
metadata:
  name: exec-monitor
  namespace: dojo-cilium
spec:
  kprobes:
  - call: "sys_execve"
    syscall: true
    args:
    - index: 0
      type: "string"               # the filename being executed
    - index: 1
      type: "string_array"         # argv
    selectors:
    - matchNamespaces:
      - operator: In
        values:
        - "dojo-cilium"
      matchActions:
      - action: Post               # emit the event (don't enforce)
```

**Enforce: block execution of /bin/bash in a namespace:**

```yaml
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
        operator: Equal
        values:
        - "/bin/bash"
      matchNamespaces:
      - operator: In
        values:
        - "dojo-cilium"
      matchActions:
      - action: Sigkill
```

The key distinction: `security_bprm_check` is an LSM hook that runs *before* the binary is loaded into memory. `Sigkill` sent from here kills the process before the shell ever gets a chance to run.

---

## File Access Monitoring

Monitor reads of sensitive files:

```yaml
apiVersion: cilium.io/v1alpha1
kind: TracingPolicy
metadata:
  name: sensitive-file-read
spec:
  kprobes:
  - call: "security_file_open"
    syscall: false
    return: false
    args:
    - index: 0
      type: "file"                 # kernel file struct
    selectors:
    - matchArgs:
      - index: 0
        operator: Prefix
        values:
        - "/etc/shadow"
        - "/etc/ssh/"
        - "/root/.ssh/"
      matchActions:
      - action: Post
      - action: Sigkill            # block the read and kill the reader
```

**Tracking file descriptor lifecycle** (`FollowFD`):

```yaml
kprobes:
- call: "sys_openat"
  syscall: true
  args:
  - index: 0
    type: "int"       # dirfd
  - index: 1
    type: "string"    # filename
  - index: 2
    type: "int"       # flags
  selectors:
  - matchArgs:
    - index: 1
      operator: Prefix
      values:
      - "/etc/passwd"
    matchActions:
    - action: FollowFD
      argFd: 0        # track the returned fd
      argName: 1      # associate it with the filename

- call: "sys_read"
  syscall: true
  args:
  - index: 0
    type: "fd"         # file descriptor (FollowFD resolves to filename)
  selectors:
  - matchActions:
    - action: Post     # emit when this tracked fd is read
```

---

## Network Event Monitoring

Tetragon can monitor network syscalls with process context:

```yaml
spec:
  kprobes:
  - call: "tcp_connect"
    syscall: false
    args:
    - index: 0
      type: "sock"      # kernel sock struct
    selectors:
    - matchActions:
      - action: Post
```

This emits a `process_kprobe` event for every TCP connection attempt, with:
- Full process tree (PID, parent PID, binary path, cmdline)
- Pod metadata (namespace, pod name, labels)
- Network 4-tuple (src IP, dst IP, src port, dst port)

Combined with Cilium network policy, this gives you complete visibility: network policy drops the packet (flow event in Hubble), and Tetragon shows *which process* attempted the connection.

---

## Reading Tetragon Events

Events are exported as JSON to stdout of the tetragon-agent:

```bash
# Stream all events from all nodes
kubectl -n kube-system logs -l app.kubernetes.io/name=tetragon -f | \
  jq 'select(.process_exec != null) | {pod: .process_exec.process.pod.name, binary: .process_exec.process.binary}'

# Filter by binary
kubectl -n kube-system logs -l app.kubernetes.io/name=tetragon -f | \
  jq 'select(.process_exec.process.binary == "/bin/bash")'

# Filter by namespace
kubectl -n kube-system logs -l app.kubernetes.io/name=tetragon -f | \
  jq 'select(.process_exec.process.pod.namespace == "dojo-cilium")'
```

Using the `tetra` CLI:

```bash
# Install
kubectl -n kube-system exec ds/tetragon -- tetra getevents -o compact

# Filter by pod
kubectl -n kube-system exec ds/tetragon -- tetra getevents \
  --namespace dojo-cilium \
  --pod my-pod \
  -o compact

# Filter by process name
kubectl -n kube-system exec ds/tetragon -- tetra getevents \
  --process bash \
  -o compact
```

---

## TracingPolicy Selector Reference

| Selector | Purpose |
|----------|---------|
| `matchArgs` | Filter on kernel function argument values |
| `matchNamespaces` | Filter by kernel namespace (pid, net, mnt) |
| `matchCapabilities` | Filter by process capabilities |
| `matchNamespaceChanges` | Trigger on namespace transitions (container escape detection) |
| `matchCapabilityChanges` | Trigger on capability changes (privilege escalation) |
| `matchPIDs` | Filter to specific PIDs or PID ranges |
| `matchBinaries` | Filter by process binary path |

Combining selectors is AND: all conditions must match for the action to fire.

---

## LSM Hooks vs Kprobes

Tetragon supports two categories of attachment points:

**Kprobes** attach to any exported kernel function. They are fragile across kernel versions because function names and signatures can change. Best for specific kernel behavior not covered by LSM.

**LSM hooks** (Linux Security Module API) are stable interfaces designed for security enforcement. They have fixed signatures across kernel versions and are the correct choice for security-critical policies:

| LSM Hook | When it fires |
|----------|---------------|
| `security_bprm_check` | Before executing a binary (execve) |
| `security_file_open` | Before opening a file |
| `security_socket_connect` | Before a TCP/UDP connect |
| `security_socket_bind` | Before binding a socket |
| `security_sb_mount` | Before mounting a filesystem |
| `security_task_kill` | Before sending a signal to a process |
| `security_capable` | Before checking process capabilities |

Tetragon requires `CONFIG_LSM=bpf` in the kernel config (available in kernels ≥ 5.7).

---

## Key Takeaways

- Tetragon attaches to kernel functions (kprobes) and LSM hooks, not at the syscall userspace boundary — this enables sub-millisecond in-kernel enforcement.
- `TracingPolicy` CRDs define what to hook, what to extract, and what action to take. `Sigkill` from inside the BPF program terminates a process before its syscall returns.
- `security_bprm_check` is the correct LSM hook for exec monitoring — it fires before the binary is loaded, with no race condition.
- The `FollowFD` action tracks file descriptors across open/read/write syscalls, correlating operations across BPF programs.
- Tetragon events include the full process tree with pod metadata — no post-processing enrichment step needed.

## Debugging Tetragon Runtime Security

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `tetra status` shows BPF programs not loaded | Kernel lacks `CONFIG_LSM=bpf` or kernel version < 5.7 for LSM hooks | Check `uname -r` and `cat /boot/config-$(uname -r) | grep CONFIG_LSM`; upgrade kernel if needed |
| TracingPolicy applied but no events appear in `tetra getevents` | The `matchArgs` selector is too restrictive and no kernel calls match; or the kprobe function name is wrong | Test with an empty selector first; verify the kernel function name with `cat /proc/kallsyms | grep <func>` |
| Sigkill action fires but process is not killed | The kprobe is on a kretprobe (function return); the process already executed by the time Sigkill is sent | Attach to the entry point (kprobe, not kretprobe) or use an LSM hook that fires before execution |
| `security_bprm_check` hook fires but shell binary still runs | A race condition between the hook and binary loading; the hook is on the wrong kernel function | Use `security_bprm_check` with `syscall: false`; confirm it's being hit with a Post action first before adding Sigkill |
| Tetragon events missing Kubernetes pod metadata | Pod metadata enrichment failed; cilium-agent not running or Tetragon cannot access the K8s API | Check tetragon-agent logs for "failed to get pod" errors; verify RBAC for the tetragon service account |
| FollowFD action misses some read events | `argFd` index is wrong; the returned fd from `openat` is tracked at the wrong argument position | For `openat`, the return value is the fd; use `kretprobe` with `argFd` pointing to the return value |
| TracingPolicy rejects with "unknown field" | CRD version mismatch; applying a Tetragon 1.2 policy to a Tetragon 1.0 agent | Match the TracingPolicy API version to the installed Tetragon version |

### Diagnose each

```bash
# Check which BPF programs Tetragon has loaded
kubectl -n kube-system exec ds/tetragon -- tetra status

# Stream exec events in compact format for a specific namespace
kubectl -n kube-system exec ds/tetragon -- \
  tetra getevents --namespace <namespace> -o compact

# Check if the target kernel function exists (required before writing a kprobe)
kubectl -n kube-system exec ds/tetragon -- \
  grep security_bprm_check /proc/kallsyms

# Check tetragon-agent logs for errors
kubectl -n kube-system logs ds/tetragon | grep -E "error|Error|failed" | tail -20

# Verify Tetragon's RBAC can access pod metadata
kubectl auth can-i get pods --as=system:serviceaccount:kube-system:tetragon
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain the key architectural difference between Tetragon and Falco in terms of where enforcement decisions are made.
2. Explain why `security_bprm_check` is the correct LSM hook for blocking `execve` and what would go wrong using a kprobe on `sys_execve` with Sigkill.
3. Write a `TracingPolicy` that monitors all `openat` syscalls for files under `/etc/ssh/` and emits a `Post` event (no enforcement).
4. Explain what `matchNamespaceChanges` and `matchCapabilityChanges` selectors detect and what real-world attack they catch.
5. Describe the `FollowFD` action: what it tracks, across which syscalls, and why it's needed to correlate an `openat` and a subsequent `read`.
6. Explain the difference between a TracingPolicy and a TracingPolicyNamespaced and give the use case for each.
7. Walk through the Tetragon event JSON structure for a process execution event and name the five fields that give you the full process tree with pod context.
8. Explain why kprobes are fragile across kernel versions while LSM hooks are stable, and give a concrete example of a kprobe that would break on a minor kernel update.

➡ Next: Module 8 — Cilium Service Mesh
