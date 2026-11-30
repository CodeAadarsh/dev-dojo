# Runc From Scratch

The containerd service crashed on a production node. The engineer needs to run a critical diagnostic container, but `docker` and `ctr` are both unusable. Someone remembers: "runc is still there — can we use that directly?"

Most engineers answer "I don't know how." This challenge makes you that person who does.

---

## Background: The Container Runtime Stack

What most people think Docker is:

```
developer → docker CLI → dockerd → containerd → runc → kernel
```

What actually creates the container:

```
runc → kernel
  │
  ├── clone(CLONE_NEWNS | CLONE_NEWPID | CLONE_NEWNET | ...)  # namespaces
  ├── mount(rootfs)                                            # pivot_root
  ├── cgroup setup                                            # resource limits
  └── exec(process)                                           # container process
```

`runc` is the reference OCI (Open Container Initiative) runtime. It reads a spec file (`config.json`), sets up Linux primitives, and executes the container process. That's all. It needs:

1. A `rootfs/` directory — the container's filesystem
2. A `config.json` — the OCI runtime spec describing namespaces, mounts, capabilities, process, etc.

These two things together are called an **OCI bundle**.

---

## The OCI Bundle Structure

```
/path/to/bundle/
├── config.json    ← OCI runtime spec (namespace config, mounts, process, security)
└── rootfs/        ← the container filesystem (what becomes /)
    ├── bin/
    ├── etc/
    ├── lib/
    └── ...
```

`runc spec` generates a template `config.json`. You then modify it to describe your container.

---

## OCI Runtime Spec: The Key Sections

```json
{
  "ociVersion": "1.0.2",
  "process": {
    "terminal": false,
    "user": {"uid": 0, "gid": 0},
    "args": ["/bin/sh", "-c", "echo hello"],
    "env": ["PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin"],
    "cwd": "/"
  },
  "root": {
    "path": "rootfs",    ← relative to bundle dir, or absolute
    "readonly": false
  },
  "hostname": "my-container",
  "mounts": [
    {"destination": "/proc", "type": "proc", "source": "proc"},
    {"destination": "/dev",  "type": "tmpfs", "source": "tmpfs", "options": ["nosuid","strictatime","mode=755","size=65536k"]}
  ],
  "linux": {
    "namespaces": [
      {"type": "pid"},
      {"type": "network"},
      {"type": "ipc"},
      {"type": "uts"},
      {"type": "mount"}
    ]
  }
}
```

Note: no user namespace by default in runc spec. That means the container runs as the host user (usually root when using `sudo runc`).

---

## The Scenario

A privileged container `dojo-runc` is running with `runc` installed. Inside it:
- An Alpine rootfs is at `/bundle/rootfs/`
- A base `config.json` has been generated at `/bundle/config.json` via `runc spec`

Your job:
1. Enter `dojo-runc`
2. Modify `config.json` so the container process writes a marker file `/dojo-marker` to the rootfs
3. Run the container: `runc run dojo-payload` (from `/bundle`)
4. Verify: `runc list` shows the container, and the marker file exists

---

## Mission

The exact conditions `verify.sh` checks:

1. The `dojo-runc` privileged container is running
2. Inside it, `runc list` shows a container named `dojo-payload` with status `stopped` or `running`
   (stopped = process completed but state persisted; running = still alive)
3. The marker file `/bundle/rootfs/dojo-marker` exists inside `dojo-runc`

> **Why stopped?** `runc run` runs the container process to completion. If the process exits, the container state is `stopped` but persists until `runc delete`. Both states prove it ran.

This is a **verifier** challenge — run `verify.sh` when done.

---

## The runc Workflow

```
# 1. Enter the privileged container
docker exec -it dojo-runc bash

# 2. Inspect the generated spec
cd /bundle
cat config.json

# 3. Edit config.json — change args to write the marker:
#    "args": ["/bin/sh", "-c", "echo dojo-was-here > /dojo-marker"]
#    You can use sed or vi or any tool available inside the container

# 4. Run the container
runc run dojo-payload

# 5. Check state
runc list
runc state dojo-payload

# 6. Check the marker
ls -la /bundle/rootfs/dojo-marker
cat /bundle/rootfs/dojo-marker
```

---

## The runc Root Directory

By default, `runc` stores container state in `/run/runc/`. Each container gets a directory there:

```
/run/runc/
└── dojo-payload/
    └── state.json    ← container state: pid, status, bundle path
```

`runc list` reads all state.json files and displays them. This is what `verify.sh` queries.

---

## Why This Matters

Understanding runc directly matters for:
- **Debugging**: when Docker's daemon is unavailable or corrupt, runc still works
- **Custom runtimes**: writing a container runtime (Kata Containers, gVisor, etc.) means implementing the same interface runc implements
- **Security research**: understanding exactly what primitives runc uses helps audit escapes
- **Kubernetes debugging**: kubelet calls the CRI (containerd), which calls runc; knowing each layer helps isolate failures

---

## ASCII: Where runc Fits

```
  Container Runtime Stack (Linux)
  ───────────────────────────────
  kubelet ──► containerd ──► runc ──► kernel
  docker  ──► dockerd    ──► runc ──► kernel
  YOU     ──────────────────► runc ──► kernel   ← this challenge
                               │
                        reads bundle/
                        config.json
                        rootfs/
```

---

## Setup

```bash
bash courses/course-37-docker-internals/challenges/18-runc-from-scratch/setup.sh
```

After setup, `dojo-runc` is running with runc + Alpine rootfs + generated config.json inside.

> **Note:** runc doesn't run natively on macOS. The privileged container is the Linux environment where runc operates.
