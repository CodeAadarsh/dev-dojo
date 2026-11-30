# Challenge 02 — Build a Container by Hand

## Incident Brief

A platform team post-mortem concluded: "Engineers who understand only the Docker CLI
are a liability when containerd or runc misbehaves at 3 AM." This challenge exists
to close that gap.

You will build a working, isolated process — with its own filesystem root, its own PID
space, its own network namespace, and a CPU quota — using nothing but kernel primitives.
No Docker. No containerd. No runc. Just `unshare`, `mount`, `pivot_root`, and cgroup
filesystem writes.

This is what runc does in roughly 3,000 lines of Go.

---

## What Makes a Container?

A "container" is not a kernel object. It is a convention — a process with:

1. **Namespace isolation** — the process cannot see other processes, network interfaces,
   or mount points belonging to the host.
2. **A private root filesystem** — `pivot_root` or `chroot` changes what `/` means.
3. **Resource limits** — cgroups cap CPU, memory, and I/O so the process cannot starve
   neighbours.

That's it. Docker and Kubernetes are orchestrators that set these up and manage their
lifecycles. The kernel itself does not know what a container is.

---

## Linux Namespaces

The kernel currently has 8 namespace types:

| Namespace | Flag          | Isolates                                   |
|-----------|---------------|--------------------------------------------|
| `mnt`     | `CLONE_NEWNS` | Mount tree — each namespace has its own    |
| `pid`     | `CLONE_NEWPID`| Process IDs — PID 1 inside is not host PID |
| `net`     | `CLONE_NEWNET`| Network interfaces, routes, iptables        |
| `uts`     | `CLONE_NEWUTS`| Hostname and domainname                    |
| `ipc`     | `CLONE_NEWIPC`| SysV IPC, POSIX message queues             |
| `user`    | `CLONE_NEWUSER`| UID/GID mappings                          |
| `cgroup`  | `CLONE_NEWCGROUP`| Cgroup root view                        |
| `time`    | `CLONE_NEWTIME`| System clock offsets (Linux 5.6+)         |

Docker uses all of these. This challenge uses mnt, pid, net, and uts.

---

## unshare — The Core Tool

`unshare` calls `clone(2)` or `unshare(2)` with the namespace flags you request, then
forks a child process into those new namespaces.

```bash
unshare --mount --pid --net --uts --fork --mount-proc /bin/bash
```

Flag meanings:
- `--mount`     — new mount namespace (changes to mounts are invisible to parent)
- `--pid`       — new PID namespace (child sees itself as PID 1)
- `--net`       — new network namespace (no interfaces except loopback)
- `--uts`       — new UTS namespace (can change hostname without affecting host)
- `--fork`      — necessary for `--pid` to take effect correctly
- `--mount-proc`— remounts `/proc` in the new namespace (so `ps` works correctly)

After running this, check the namespace inodes:

```bash
ls -la /proc/self/ns/
```

You will see symlinks like `pid -> pid:[4026532345]` — the inode number identifies
the namespace. It is different from the host's `/proc/1/ns/pid` inode.

---

## The Root Filesystem

The container needs its own root. We pre-built a minimal busybox rootfs at
`/opt/dojo-rootfs`. Its layout:

```
/opt/dojo-rootfs/
├── bin/        (busybox + symlinks: sh, ls, cat, echo, hostname)
├── sbin/
├── lib/
├── lib64/
├── proc/
├── sys/
├── dev/
├── tmp/
├── etc/
│   └── hostname  ("dojo-container")
└── old_root/   (pivot_root puts the old root here temporarily)
```

---

## pivot_root vs chroot

### chroot

`chroot(2)` changes `AT_FDCWD` for a process, making it think `/` is a subtree.
But the old root is still accessible via open file descriptors and `/proc/1/root`.
It is a jailbreak waiting to happen:

```bash
# Classic chroot escape (requires CAP_SYS_CHROOT):
mkdir -p /escape
chroot /escape
cd ../../../../
```

### pivot_root

`pivot_root(new_root, put_old)` swaps the mount namespace's root mount:

```
pivot_root /opt/dojo-rootfs /opt/dojo-rootfs/old_root
```

The old root is now at `/old_root`. Then unmount it:

```bash
umount -l /old_root
rmdir /old_root
```

Now there is no path to the old filesystem. The old root is unreachable. This is
why Docker uses `pivot_root`, not `chroot`.

**Requirements for pivot_root:**
1. Must be in a new mount namespace (created by `unshare --mount`)
2. `new_root` must be a bind-mounted directory
3. `put_old` must be under `new_root`
4. Must be run as root

---

## Cgroup v2 — CPU Quota

Cgroup v2 uses a unified hierarchy at `/sys/fs/cgroup/`. Each cgroup is a directory.

### Key cpu controller files

| File          | Meaning                                                        |
|---------------|----------------------------------------------------------------|
| `cpu.weight`  | Proportional share (default 100). Higher = more time.         |
| `cpu.max`     | `quota period` in microseconds. `50000 100000` = 50% one CPU. |
| `cpu.stat`    | Counters: usage_usec, user_usec, system_usec, throttled_usec  |
| `cgroup.procs`| Write a PID here to move it into this cgroup.                 |

### Setting a 50% CPU cap

```bash
mkdir -p /sys/fs/cgroup/dojo-container
# Enable cpu controller if not already in subtree_control
echo "+cpu" >> /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true

# Move the unshare PID into the cgroup
echo <PID> > /sys/fs/cgroup/dojo-container/cgroup.procs

# Cap at 50ms per 100ms period = 50% of one CPU
echo "50000 100000" > /sys/fs/cgroup/dojo-container/cpu.max
```

---

## Step-by-Step

### Terminal 1 (inside the container)

```bash
docker exec -it dojo-kernel-container bash

# Step 1: Create new namespaces
unshare --mount --pid --net --uts --fork --mount-proc /bin/bash

# You are now in a new shell. Verify namespaces:
ls -la /proc/self/ns/
# (inode numbers differ from host's /proc/1/ns/)

# Set the hostname in the new UTS namespace (does not affect host):
hostname dojo-container
hostname

# Step 2: Bind-mount the rootfs (required before pivot_root)
mount --bind /opt/dojo-rootfs /opt/dojo-rootfs

# Step 3: pivot_root
cd /opt/dojo-rootfs
mkdir -p old_root
pivot_root . old_root
cd /

# Unmount the old root (lazy unmount with -l is safest)
umount -l /old_root
rmdir /old_root

# Step 4: Mount /proc in the new root (now we're inside the new FS)
mount -t proc proc /proc

# Verify: ps should only show your shell and ps itself
ps aux

# Check filesystem root
ls /
```

### Terminal 2 (another exec into the container)

```bash
docker exec -it dojo-kernel-container bash

# Find the PID of the unshare process
# (it ran /bin/bash — look for the one not in the initial ns)
ls -la /proc/*/ns/pid 2>/dev/null | sort -t'[' -k2 | tail -20

# Or: compare ns inodes
HOST_PID_NS=$(readlink /proc/1/ns/pid)
for pid in /proc/[0-9]*/ns/pid; do
  NS=$(readlink "$pid" 2>/dev/null)
  if [ "$NS" != "$HOST_PID_NS" ]; then
    echo "Different namespace: $pid -> $NS"
  fi
done

# Create cgroup and set cpu.max
mkdir -p /sys/fs/cgroup/dojo-container
echo "+cpu" >> /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true
echo <PID_FROM_ABOVE> > /sys/fs/cgroup/dojo-container/cgroup.procs
echo "50000 100000" > /sys/fs/cgroup/dojo-container/cpu.max

# Verify
cat /sys/fs/cgroup/dojo-container/cpu.max
# Should print: 50000 100000
```

---

## Running verify.sh

From your Mac, once both steps are done:

```bash
bash courses/course-44-linux-kernel/challenges/02-build-a-container-by-hand/verify.sh
```

The verifier checks:
1. Container is running
2. Multiple PID namespace inodes exist in `/proc/*/ns/pid`
3. `/sys/fs/cgroup/dojo-container/` exists
4. `cpu.max` is not the default `max 100000`

---

## Connection to Kubernetes

When `kubelet` asks containerd to start a Pod, containerd calls runc. runc does
exactly what you just did:

1. `clone(CLONE_NEWNS | CLONE_NEWPID | CLONE_NEWNET | CLONE_NEWUTS, ...)`
2. Bind-mounts the OCI image layers (overlay filesystem) to a bundle directory
3. Calls `pivot_root` to swap to the bundle
4. Writes the container's PID to the cgroup specified in the Pod's `resources:`
5. Drops capabilities per the SecurityContext

Understanding this path means you can diagnose OCI runtime errors, debug
`failed to create containerd task` messages, and understand why `--privileged`
is as dangerous as it is.
