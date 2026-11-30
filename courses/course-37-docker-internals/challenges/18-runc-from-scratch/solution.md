# Solution: Runc From Scratch

## Step 1 — Enter the privileged container

```bash
docker exec -it dojo-runc bash
```

You are now inside the Linux environment where `runc` runs.

## Step 2 — Inspect the generated bundle

```bash
cd /bundle
ls -la
# config.json  rootfs/

ls rootfs/
# bin  dev  etc  home  lib  media  mnt  opt  proc  root  run  sbin  srv  sys  tmp  usr  var

cat config.json
# Full OCI runtime spec — 100+ lines of JSON
```

The key section is `process`:

```json
"process": {
    "terminal": false,
    "user": {
        "uid": 0,
        "gid": 0
    },
    "args": [
        "sh"
    ],
    ...
}
```

## Step 3 — Modify config.json to write the marker

The process needs to write `/dojo-marker`. Change `args` from `["sh"]` to a sh command that writes the file:

```bash
# Method A: sed (clean, scriptable)
sed -i 's|"args": \["sh"\]|"args": ["sh", "-c", "echo dojo-was-here > /dojo-marker"]|' config.json

# Method B: manual edit with vi
vi config.json
# Find "args": ["sh"]
# Change to: "args": ["sh", "-c", "echo dojo-was-here > /dojo-marker"]
```

Verify the change:

```bash
grep -A3 '"args"' config.json
```

## Step 4 — Run the container with runc

From the bundle directory (runc looks for `config.json` and `rootfs/` relative to CWD, or via `--bundle`):

```bash
cd /bundle
runc run dojo-payload
```

The container process runs `sh -c 'echo dojo-was-here > /dojo-marker'` and exits immediately. No output — the shell just writes the file and exits.

If you get an error about `dojo-payload` already existing, delete and retry:

```bash
runc delete dojo-payload 2>/dev/null || true
runc run dojo-payload
```

## Step 5 — Verify state

```bash
runc list
# ID           PID    STATUS   BUNDLE    CREATED                          OWNER
# dojo-payload 0      stopped  /bundle   2024-01-15T10:30:00.000000000Z   root

runc state dojo-payload
# {
#   "ociVersion": "1.0.2",
#   "id": "dojo-payload",
#   "pid": 0,
#   "status": "stopped",
#   "bundle": "/bundle",
#   ...
# }

ls -la /bundle/rootfs/dojo-marker
cat /bundle/rootfs/dojo-marker
# dojo-was-here
```

## Step 6 — Run the verifier (from host)

```bash
bash courses/course-37-docker-internals/challenges/18-runc-from-scratch/verify.sh
```

**Flag:** `KUBE{runc_needs_only_a_bundle}`

---

## What runc Actually Does — The Kernel Calls

When you ran `runc run dojo-payload`, this happened at the kernel level:

```
runc run dojo-payload
  │
  ├─ parse config.json
  ├─ prepare cgroups (if configured)
  ├─ clone(CLONE_NEWNS | CLONE_NEWPID | CLONE_NEWNET | CLONE_NEWIPC | CLONE_NEWUTS)
  │    └─ child process now has new namespaces
  ├─ pivot_root /bundle/rootfs  → becomes the child's /
  ├─ mount /proc, /dev, etc. inside the new mount namespace
  ├─ setgroups, setgid, setuid  → set process identity
  ├─ apply seccomp profile      → syscall filter
  ├─ apply capabilities         → drop unneeded Linux caps
  └─ execve("sh", ["-c", "echo dojo-was-here > /dojo-marker"])
       └─ process runs; writes /dojo-marker; exits
```

The `runc list` / `runc state` commands read `/run/runc/dojo-payload/state.json` which runc writes before the container process starts.

---

## Understanding config.json Sections

**Namespaces** — what gets isolated:
```json
"namespaces": [
  {"type": "pid"},      // private PID space
  {"type": "network"},  // private network stack
  {"type": "ipc"},      // private System V IPC
  {"type": "uts"},      // private hostname
  {"type": "mount"}     // private filesystem view
]
```

**Mounts** — what gets mounted inside:
```json
"mounts": [
  {"destination": "/proc", "type": "proc", "source": "proc"},
  {"destination": "/dev", "type": "tmpfs", "source": "tmpfs", ...}
]
```

Without `/proc`, `/bin/ps` and `/bin/top` won't work inside the container. Without `/dev`, many programs fail to open file descriptors.

**Capabilities** — what Linux capabilities the process has:
```json
"capabilities": {
  "bounding":    ["CAP_NET_BIND_SERVICE", ...],
  "permitted":   ["CAP_NET_BIND_SERVICE", ...],
  "effective":   ["CAP_NET_BIND_SERVICE", ...],
  "inheritable": [],
  "ambient":     []
}
```

This is where Docker's `--cap-drop ALL --cap-add NET_BIND_SERVICE` ends up in the config.

---

## Attacker's View

runc itself is a frequent target of container escape CVEs:
- **CVE-2019-5736** (runc < 1.0-rc6): A malicious container could overwrite the runc binary via `/proc/self/exe`, gaining host root when the next container started
- **CVE-2021-30465** (runc < 1.0.0-rc95): Volume mount race condition allowing path traversal to host filesystem

Understanding the bundle structure helps you audit whether your runc version and config.json are vulnerable to known attack patterns.

---

## Hardening Preview

**Minimal required capabilities only:**

```json
"capabilities": {
  "bounding":  [],
  "permitted": [],
  "effective": [],
  "inheritable": [],
  "ambient":   []
}
```

**Read-only rootfs:**

```json
"root": {
  "path": "rootfs",
  "readonly": true
}
```

**Seccomp profile** (see challenge 21):

```json
"seccomp": {
  "defaultAction": "SCMP_ACT_ERRNO",
  "architectures": ["SCMP_ARCH_X86_64"],
  "syscalls": [
    {"names": ["read","write","exit","exit_group","..."], "action": "SCMP_ACT_ALLOW"}
  ]
}
```
