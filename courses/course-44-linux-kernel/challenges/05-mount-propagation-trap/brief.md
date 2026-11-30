# Challenge 05 — Mount Propagation Trap

## Incident Report

**Time:** 14:23 UTC  
**Severity:** P1 — 3-hour outage affecting payment processing service  
**Root cause:** Mount propagation mode set to MS_PRIVATE on the certificate volume

The secret rotation service was doing everything right: every 6 hours it fetched fresh TLS certificates from Vault and bind-mounted them into `/etc/app-creds` on the host. The certificates were there on the host. `ls /etc/app-creds` showed fresh certs. But containers kept using stale credentials and failing mTLS handshakes with upstream services.

Three hours of painful debugging later, the team discovered that `/etc/app-creds` on the host had been created with `mount --make-private`. That single flag meant: *any bind mount created on this mount point will never propagate into existing mount namespaces*. Every running container saw the old tmpfs, frozen in time at startup. The new certs simply didn't exist in containerized mount namespace reality.

The fix was one command: `mount --make-shared /etc/app-creds`. That's the entire post-mortem.

---

## Background: Linux Mount Namespaces and Propagation

### What is a Mount Namespace?

A mount namespace is a per-process (actually per-namespace) view of the filesystem hierarchy. When a container starts, the kernel creates a new mount namespace cloned from the parent. The new namespace initially inherits all existing mounts, but future mount operations in one namespace don't automatically appear in another.

```
Host namespace              Container namespace
  /                            /
  /etc/app-creds (bind)        /etc/app-creds  <-- separate view
  /var                         /var
  ...                          ...
```

### The Four Propagation Modes

Linux VFS supports four mount propagation modes. They control whether mount/unmount events on a mount point flow to other namespaces that share it.

#### 1. MS_SHARED — Bi-directional propagation

Mounts and unmounts on a shared mount propagate to all peer mounts in the same peer group, and vice versa.

```
namespace A          namespace B
  /data (shared)  <->  /data (shared)
  mount /dev/sdb1 /data  =>  appears in B automatically
```

Set with: `mount --make-shared /path`  
In /proc/self/mountinfo: `shared:N` in the optional fields

This is what you want for host-to-container cert rotation.

#### 2. MS_PRIVATE — No propagation

Mount and unmount events stay entirely within the namespace. Nothing flows in or out. This is the default for newly created mount namespaces in many configurations.

```
namespace A          namespace B
  /data (private)  -/-  /data (private)
  mount /dev/sdb1 /data  =>  invisible in B
```

Set with: `mount --make-private /path`  
In /proc/self/mountinfo: no propagation tag in optional fields

This is the culprit in the incident above.

#### 3. MS_SLAVE — Receives but doesn't send

A slave mount receives propagation from its master peer group, but mount/unmount events on the slave don't propagate back.

```
master namespace      slave namespace
  /data (shared)  ->  /data (slave, master:3)
  mount event  =>  appears in slave
  slave mount event  =>  does NOT appear in master
```

Set with: `mount --make-slave /path`  
In /proc/self/mountinfo: `master:N` in the optional fields (N = peer group of master)

Docker and many container runtimes use MS_SLAVE for the container's root filesystem. This means the host can push mounts into the container (via `--mount` flags) but the container can't accidentally pollute the host's mount table.

#### 4. MS_UNBINDABLE — Can't be bind-mounted at all

An unbindable mount is private, plus it cannot be bind-mounted elsewhere. Useful for preventing accidental re-exposure of sensitive filesystems.

Set with: `mount --make-unbindable /path`  
In /proc/self/mountinfo: `unbindable` in the optional fields

---

## Reading /proc/self/mountinfo

This file is the definitive source of truth for mount state in the current namespace. Format per line:

```
36 35 98:0 /mnt1 /mnt2 rw,noatime master:1 - ext3 /dev/root rw,errors=continue
```

Field breakdown (1-indexed):

| # | Name | Description |
|---|------|-------------|
| 1 | mount ID | Unique ID for this mount |
| 2 | parent ID | ID of parent mount (or self for root) |
| 3 | major:minor | Device numbers |
| 4 | root | Root of the mount within the filesystem |
| 5 | mount point | Where it's mounted in this namespace |
| 6 | mount options | Per-mount options (rw, noatime, etc.) |
| 7+ | optional fields | Propagation tags — see below |
| sep | `-` | Separator between optional and fixed fields |
| n+1 | filesystem type | ext4, tmpfs, overlay, etc. |
| n+2 | mount source | Device or "none" for virtual filesystems |
| n+3 | super options | Filesystem-level options |

The optional fields (column 7 onwards, before the `-`) contain the propagation info:

| Tag | Meaning |
|-----|---------|
| `shared:N` | MS_SHARED, peer group N |
| `master:N` | MS_SLAVE, master is peer group N |
| `propagate_from:N` | MS_SLAVE with unbindable ancestry |
| `unbindable` | MS_UNBINDABLE |
| *(absent)* | MS_PRIVATE |

### Parsing mountinfo with standard tools

```bash
# Show all mounts with their propagation
cat /proc/self/mountinfo

# Filter to a specific path
cat /proc/self/mountinfo | grep '/opt/'

# Show only shared mounts
cat /proc/self/mountinfo | grep 'shared:'

# Show only slave mounts
cat /proc/self/mountinfo | grep 'master:'

# Pretty print: mountpoint + propagation field only
awk '{
  mp = $5
  prop = "private"
  for (i=7; i<=NF; i++) {
    if ($i == "-") break
    if ($i ~ /^shared:/) prop = $i
    if ($i ~ /^master:/) prop = $i
    if ($i == "unbindable") prop = "unbindable"
  }
  print mp, "=>", prop
}' /proc/self/mountinfo
```

---

## How Docker Defaults Work

When Docker creates a container, it:

1. Clones the host mount namespace
2. Runs `pivot_root` to switch to the container rootfs (or uses `chroot`)
3. Makes the new root a slave: `mount --make-rslave /`

This means:
- The host can push new bind mounts into the container namespace (they propagate slave → master direction)
- The container cannot pollute the host namespace (reverse direction is blocked)

But for volumes explicitly declared as `mountPropagation: Bidirectional` in a Kubernetes PodSpec, kubelet will mount them with `MS_SHARED` so that processes inside the container can create mounts that appear on the host (needed for FUSE filesystems, CSI node plugins, etc.).

```yaml
# K8s PodSpec — explicit propagation
volumes:
  - name: host-creds
    hostPath:
      path: /etc/app-creds
containers:
  - name: cert-rotator
    volumeMounts:
      - name: host-creds
        mountPath: /etc/app-creds
        mountPropagation: Bidirectional  # MS_SHARED
```

Default `mountPropagation` is `HostToContainer` (MS_SLAVE). `Bidirectional` requires `privileged: true`.

---

## Discovery Path

```
1. Enter the container
   docker exec -it dojo-kernel-mount bash

2. Read the scenario description
   cat /etc/dojo-mount-hint

3. Examine mount propagation state
   cat /proc/self/mountinfo | grep '/opt/'

4. Identify the shared mount (has 'shared:' in optional fields)
   # Look for a line like:
   # 42 20 0:30 / /opt/shared-vol rw,relatime shared:5 - tmpfs tmpfs rw
   # vs
   # 43 20 0:31 / /opt/private-vol rw,relatime - tmpfs tmpfs rw
   # (no propagation tag => private)

5. Read the flag
   cat /opt/shared-vol/secret/flag.txt
```

### Why /opt/private-vol has no flag

Because the scenario models the incident: a bind mount on a private volume is invisible to child namespaces. If you were to `unshare -m` to enter a child mount namespace and then bind-mount something under `/opt/private-vol`, it would vanish. The flag is only where propagation works correctly.

---

## Key Takeaway

Mount propagation mode is a silent default that breaks container-to-host filesystem sharing. When you see "my volume is there on the host but the container doesn't see new files":

1. `cat /proc/self/mountinfo | grep 'shared:'` — is the host mount point shared?
2. `findmnt -o TARGET,PROPAGATION /path` — higher-level view
3. Fix: `mount --make-shared /path` on the host before the container starts, or set `mountPropagation: Bidirectional` in the PodSpec

The kubernetes [volume propagation docs](https://kubernetes.io/docs/concepts/storage/volumes/#mount-propagation) are the canonical reference for the K8s side of this.
