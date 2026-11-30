# Namespaces: The Isolation Primitive Beneath Every Container

In 2019, a CVE (CVE-2019-5736) in runc allowed a malicious container to overwrite the host's runc binary by exploiting a race condition in `/proc/self/exe` file descriptor handling during container exec. The fix required understanding how the PID namespace and mount namespace interact — specifically, that a container process's view of `/proc/self/exe` could be made to point to a different inode than the host expected. Without a thorough understanding of namespace semantics, this class of breakout is invisible. This module derives how all eight namespace types work from first principles.

---

## What a Namespace Actually Is

A namespace is a kernel data structure that wraps a global resource and makes it appear as a private instance to the processes inside it. Processes in different instances of the same namespace type see different views of that resource; processes in the same instance share one view.

The implementation is consistent: each namespace type has a struct (e.g., `struct pid_namespace`, `struct net`), and each process's `task_struct->nsproxy` holds pointers to one instance of each namespace type:

```text
struct nsproxy {
    struct uts_namespace   *uts_ns;    // hostname, domainname
    struct ipc_namespace   *ipc_ns;    // SysV IPC, POSIX MQ
    struct mnt_namespace   *mnt_ns;    // mount table (what is mounted where)
    struct pid_namespace   *pid_ns_for_children;  // PID allocation
    struct net             *net_ns;    // network stack, interfaces, routes
    struct cgroup_namespace *cgroup_ns; // cgroup root view
    struct time_namespace  *time_ns;    // monotonic/boottime clock offsets
};
```

User namespace is NOT in `nsproxy` — it is in `task_struct->cred->user_ns` because it affects credential/capability checks everywhere.

---

## All 8 Namespace Types

```text
  Namespace  │ Isolates                        │ CLONE flag          │ Linux version
  ───────────┼─────────────────────────────────┼─────────────────────┼──────────────
  UTS        │ hostname, NIS domainname        │ CLONE_NEWUTS        │ 2.6.19
  IPC        │ SysV IPC, POSIX MQ              │ CLONE_NEWIPC        │ 2.6.19
  MNT        │ mount table (what is mounted)   │ CLONE_NEWNS         │ 2.4.19
  PID        │ process ID number space         │ CLONE_NEWPID        │ 3.8
  NET        │ network interfaces/routes/sockets│ CLONE_NEWNET       │ 2.6.24
  USER       │ UID/GID mappings, capabilities  │ CLONE_NEWUSER       │ 3.8
  CGROUP     │ cgroup root visibility          │ CLONE_NEWCGROUP     │ 4.6
  TIME       │ CLOCK_MONOTONIC/BOOTTIME offset │ CLONE_NEWTIME       │ 5.6
```

---

## Inheritance: Which Namespaces Are Shared on fork()

```text
  fork() (no CLONE_NEW* flags)
  ─────────────────────────────
  Parent ──► nsproxy (shared, refcount++)
  Child  ──► SAME nsproxy pointer
  
  All namespaces are inherited — child sees identical hostname,
  IPC, mounts, PIDs, network, cgroups, time as parent.

  clone(CLONE_NEWPID | CLONE_NEWNET)
  ───────────────────────────────────
  Kernel calls copy_namespaces():
    - New pid_namespace created (child is PID 1 inside it)
    - New net namespace created (empty: no interfaces except lo)
    - UTS, IPC, MNT, USER, CGROUP, TIME: same as parent (inherited)
  
  CLONE_NEWUSER is special:
    - Can be called by unprivileged user (no CAP_SYS_ADMIN needed)
    - After creating user namespace, process has FULL capabilities
      WITHIN that namespace (but not on host)
    - Used as the gateway for rootless containers

  Namespace creation order for rootless containers:
    1. CLONE_NEWUSER  (unprivileged, grants caps inside namespace)
    2. CLONE_NEWNS    (requires CAP_SYS_ADMIN → now available inside user ns)
    3. CLONE_NEWPID, CLONE_NEWNET, CLONE_NEWUTS, CLONE_NEWIPC
```

---

## /proc/<pid>/ns: Namespaces as Inode Handles

```bash
docker run --rm ubuntu:24.04 bash -c '
  ls -la /proc/self/ns/
'
# Output:
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/cgroup -> cgroup:[4026531835]
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/ipc    -> ipc:[4026531839]
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/mnt    -> mnt:[4026531840]
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/net    -> net:[4026531992]
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/pid    -> pid:[4026531836]
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/time   -> time:[4026531834]
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/user   -> user:[4026531837]
# lrwxrwxrwx 1 root root 0 Nov 28 /proc/self/ns/uts    -> uts:[4026531838]
```

The number in brackets is the **inode number**. Two processes in the same namespace have the same inode number for that namespace type. This is how `nsenter` determines whether two processes share a namespace — it compares inodes.

```bash
# Compare namespace membership of two processes:
docker run --rm ubuntu:24.04 bash -c '
  sleep 100 &
  PID=$!
  echo "Self net inode:    $(stat -L /proc/self/ns/net | grep Inode | awk "{print \$2}")"
  echo "sleep net inode:   $(stat -L /proc/$PID/ns/net | grep Inode | awk "{print \$2}")"
  # Same → same network namespace
  kill $PID
'
```

The namespace file `/proc/<pid>/ns/<type>` acts as a bind-mountable reference to the namespace object. If you bind-mount it (`mount --bind /proc/1234/ns/net /run/ns/my-net-ns`), the namespace persists even after all processes in it exit — the inode is pinned by the mount. This is how `ip netns` stores named network namespaces in `/var/run/netns/`.

---

## PID Namespace: The Translation Layer

A PID namespace creates a new PID number space. The first process in it has PID 1. The same process has a DIFFERENT PID in ancestor namespaces.

```text
  Host (init_pid_ns)                  Container (child pid_ns)
  ──────────────────────              ──────────────────────────
  PID 1: systemd                      PID 1: nginx (host PID: 2847)
  PID 2: kthreadd                     PID 2: nginx worker (host PID: 2848)
  ...
  PID 2847: nginx          ◄─────────── same task_struct, seen as PID 1 inside
  PID 2848: nginx worker   ◄─────────── same task_struct, seen as PID 2 inside

  From host: kill -9 2847  → kills the container's PID 1 → container stops
  From container: kill -9 1 → same thing (PID 1 in container = 2847 on host)
  
  /proc inside container:
    /proc/1/   → nginx's view of itself
    /proc/2/   → nginx worker
    (no PID 2847 or 2848 visible inside the container)
```

**Why `unshare --pid` requires `--fork`:**

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # This fails to give new PID namespace to current process:
  unshare --pid --mount-proc /bin/bash &
  # Must use --fork:
  unshare --fork --pid --mount-proc /bin/bash -c "echo My PID is \$\$; ls /proc | head"
'
# Without --fork: the calling process already has a PID in the parent namespace.
# PID namespaces take effect for CHILDREN, not for the process calling unshare.
# --fork makes unshare fork() first, so the child is the one that enters the new PID ns.
# That child becomes PID 1 in the new namespace.
```

---

## Mount Namespace: Pivot Root and Container Filesystems

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Show current mount namespace:
  findmnt --output TARGET,SOURCE,FSTYPE | head -20
  
  # Create isolated mount namespace and mount a tmpfs:
  unshare --mount bash -c "
    mount -t tmpfs tmpfs /tmp/isolated
    echo hello > /tmp/isolated/test
    echo \"Inside: \$(ls /tmp/isolated)\"
  "
  echo "Outside: \$(ls /tmp/isolated)"  # Empty — the mount is gone
'
```

Docker's container setup uses `pivot_root()` (not `chroot`) to change the root filesystem:

```text
  Container filesystem setup sequence:
  1. Create new mount namespace (CLONE_NEWNS)
  2. Mount overlay filesystem (image layers) on /var/lib/docker/overlay2/<id>/merged
  3. Bind-mount /proc, /sys, /dev into the merged root
  4. chdir() to merged root
  5. pivot_root(".", ".") — atomically makes merged root the new /
     and puts old root at . (or a designated mount point)
  6. umount the old root (now hidden under .)
  7. exec() the container entrypoint

  Result: process sees only the container FS. Host FS is inaccessible
  because it is not mounted anywhere in the new mount namespace.
```

---

## User Namespaces + UID Mapping: Rootless Containers

User namespaces are the cornerstone of rootless containers. They allow an unprivileged user to create a namespace where UID 0 is mapped to their real UID on the host.

```text
  Host uid 1000 (non-root)
       │
       └── unshare(CLONE_NEWUSER)
           │
           ▼
       Inside user namespace:
         uid 0 (root) ────────────────► host uid 1000 (via uid_map)
         uid 1000     ────────────────► host uid 101000 (via subuid range)
         uid 65535    ────────────────► host uid 165535

  /proc/<pid>/uid_map format:
  ┌─────────────────────────────────────────────────────────────────┐
  │  <ns-uid-start>  <host-uid-start>  <count>                      │
  │       0               1000              1   ← uid 0 → host 1000  │
  │    1000             101000          65536   ← 65536 subordinate  │
  └─────────────────────────────────────────────────────────────────┘
  
  $ cat /proc/self/uid_map (inside rootless container)
  0          1000      1
  1       100001  65535
```

```bash
# On a Linux host (kind node or VM — not bare macOS):
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Create user ns with uid mapping:
  unshare --user --map-root-user bash -c "
    id              # uid=0(root) gid=0(root)
    cat /proc/self/uid_map
    # Output: 0  <your-host-uid>  1
    # Inside ns we are root; on host we are still non-root
    # Attempting to open /etc/shadow will fail (host uid is non-root):
    cat /etc/shadow 2>&1 || true
  "
'
```

**Capability model inside user namespaces:**

```text
  Inside user namespace:
    Capabilities are FULL (CAP_SYS_ADMIN, CAP_NET_ADMIN, etc.)
    
  What these capabilities apply to:
    CAP_SYS_ADMIN inside user ns → can mount() within own mount ns
    CAP_NET_ADMIN inside user ns → can configure own network ns
    
  What they DO NOT grant:
    Cannot affect host namespace objects
    Cannot load kernel modules (requires global CAP_SYS_MODULE)
    Cannot access raw host network
    
  Verification: kernel checks credentials against the namespace
  that owns the resource, not just the caller's current capabilities.
```

---

## newuidmap / newgidmap: Subordinate ID Ranges

For large UID ranges in rootless containers, the kernel requires a privileged helper:

```bash
# Check subuid allocation (on a Linux system):
docker run --rm --privileged ubuntu:24.04 bash -c '
  cat /etc/subuid
  # Output: ubuntu:100000:65536
  # Format: username:start:count
  # This grants user "ubuntu" the range 100000-165535 as subordinate UIDs
  
  cat /etc/subgid
  # Same for groups
'
```

`newuidmap <pid> <ns-uid> <host-uid> <count> [...]` is a setuid binary that writes to `/proc/<pid>/uid_map`. It is setuid root so it can perform the write (writing uid_map requires `CAP_SETUID` in the user namespace's parent). Without it, an unprivileged user can only map a single UID (themselves) into the namespace.

```text
  Rootless Docker/Podman flow:
  
  User runs: podman run ubuntu:24.04
       │
       ▼
  podman forks slirp4netns (user-space network proxy)
       │
       ▼
  podman calls unshare(CLONE_NEWUSER | CLONE_NEWNS | CLONE_NEWPID | ...)
       │
       ▼
  podman calls newuidmap to write /proc/<child>/uid_map
  (maps uid 0..65535 inside to host subuid range 100000..165535)
       │
       ▼
  Child now has uid 0 inside namespace, real uid on host is 100000
  Child proceeds with pivot_root, overlay mount, exec
```

---

## Network Namespace: Full Stack Isolation

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y iproute2 -q
  
  # Create a new net namespace and connect it via veth pair:
  ip netns add myns
  ip link add veth0 type veth peer name veth1
  ip link set veth1 netns myns
  
  # Configure host side:
  ip addr add 192.168.100.1/24 dev veth0
  ip link set veth0 up
  
  # Configure container side:
  ip netns exec myns ip addr add 192.168.100.2/24 dev veth1
  ip netns exec myns ip link set veth1 up
  ip netns exec myns ip link set lo up
  
  # Test connectivity:
  ip netns exec myns ping -c 2 192.168.100.1
  
  # Show: myns only sees lo and veth1, not host interfaces:
  echo "Host interfaces:"; ip link show | grep "^[0-9]" | awk "{print \$2}"
  echo "Container interfaces:"; ip netns exec myns ip link show | grep "^[0-9]" | awk "{print \$2}"
  
  # Cleanup:
  ip netns del myns
'
```

---

## nsenter: Joining an Existing Namespace

`nsenter` works by opening `/proc/<pid>/ns/<type>` and calling `setns()`:

```text
  nsenter -t <PID> --net --pid -- bash

  Kernel path:
    1. open("/proc/<PID>/ns/net", O_RDONLY) → fd1
    2. setns(fd1, CLONE_NEWNET)   → current process joins the net namespace
    3. open("/proc/<PID>/ns/pid", O_RDONLY) → fd2
    4. setns(fd2, CLONE_NEWPID)
    5. execve("/bin/bash", ...)

  Constraints:
    - Cannot setns into a user namespace you don't own (unless you have CAP_SYS_ADMIN)
    - After setns(CLONE_NEWPID), the PID namespace takes effect only for CHILDREN
      (bash will exec in new pid ns but its own PID is still from old ns)
    - To join a mount namespace: requires CAP_SYS_ADMIN
```

```bash
# Debug a running container's network namespace from the host:
docker run --rm --privileged ubuntu:24.04 bash -c '
  sleep 100 &
  PID=$!
  # Join network and pid namespaces of the sleep process:
  nsenter -t $PID --net --pid -- ip addr
  # Shows same network as sleep process, with PIDs in sleep'\''s pid namespace
  kill $PID
'
```

---

## Debugging

### Scenario 1: Container networking broken after namespace leak

```bash
# Symptoms: veth pair exists but packets not routing
# Diagnose: check if net namespace is what you expect
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y iproute2 -q
  # List all named net namespaces:
  ip netns list
  # Check if interfaces are in the right ns:
  for ns in $(ip netns list | awk "{print \$1}"); do
    echo "=== $ns ==="; ip netns exec $ns ip link show
  done
'
```

### Scenario 2: Container hostname leaking to host

```bash
# If hostname changes inside container affect host, UTS ns is shared:
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Check if container has its own UTS ns:
  CONTAINER_UTS=$(docker inspect <id> 2>/dev/null | jq -r ".[].HostConfig.UTSMode")
  echo $CONTAINER_UTS  # should be empty (private) not "host"
  # If "host": hostname changes in container affect all processes on host
'
```

### Scenario 3: Rootless container permission denied on file operations

```bash
# File has host uid 100000 but container process thinks it is uid 0:
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Show uid mapping of a rootless container process:
  cat /proc/self/uid_map
  # 0  1000  1 means uid 0 inside = uid 1000 outside
  # Files on host created by uid 0 inside are owned by uid 1000 outside
  # Files owned by host uid 0 appear as uid 65534 (overflow uid) inside
  id  # check effective uid inside
'
```

### Scenario 4: `unshare --pid` exits immediately

```bash
# Incorrect:
unshare --pid bash  # bash starts, exits, container gone — pid ns has no PID 1
# Correct:
unshare --fork --pid --mount-proc bash
# --fork: fork so bash is PID 1 (not unshare)
# --mount-proc: remount /proc to reflect new PID namespace
# Without --mount-proc: /proc still shows host PIDs
```

---

## Checkpoint

**Q1: Two containers share the same host network namespace (`--network=host`). How can you verify this programmatically without using docker inspect?**

Compare the inode numbers of their `/proc/<pid>/ns/net` symlinks. If `stat -L /proc/<pid1>/ns/net` and `stat -L /proc/<pid2>/ns/net` return the same inode number, they are in the same network namespace. The inode number is the namespace's unique kernel identifier — this method works for any namespace type and is used by `nsenter`, `lsns`, and container runtimes.

**Q2: A process calls `unshare(CLONE_NEWPID)`. What is its own PID inside the new namespace?**

The calling process itself is NOT placed into the new PID namespace — it retains its current PID. The new PID namespace only takes effect for its children. The first child it forks will have PID 1 in the new namespace. This is why `unshare --pid` requires `--fork`: without it, no process is PID 1 in the new namespace, and `fork()` from the calling process creates a child that becomes PID 1, but the caller remains in the old namespace.

**Q3: Explain why `CAP_NET_ADMIN` inside a user namespace does not let you sniff the host's network traffic.**

Capabilities are checked against the namespace that owns the resource. The host's network interfaces belong to the initial network namespace, which is owned by `init_user_ns`. A process's `CAP_NET_ADMIN` inside a child user namespace is only effective for resources in namespaces that are children of or owned by that user namespace. The initial network namespace is owned by the initial user namespace, which is not a descendant of the container's user namespace. Therefore `AF_PACKET` socket creation targeting the host interface fails with `EPERM`.

**Q4: What prevents a container from escaping by calling `setns()` with its own `/proc/1/ns/mnt` (the host's initial mount namespace)?**

`setns(CLONE_NEWNS)` requires `CAP_SYS_ADMIN` in the target namespace's owning user namespace. The host's initial mount namespace is owned by `init_user_ns`. The container process has `CAP_SYS_ADMIN` only within its own user namespace (not in `init_user_ns`). Therefore the kernel rejects the `setns()` call with `EPERM`. Additionally, by default, the container's `/proc` is from its own PID namespace, so `/proc/1` refers to the container's PID 1, not the host's.

**Q5: What does `/proc/<pid>/uid_map` contain for a process running in the initial user namespace (not in a user namespace)?**

It contains a single line: `0  0  4294967295`. This maps the full 32-bit UID range (0 to 4294967294) from namespace UID to identical host UID — a 1:1 identity mapping for the initial user namespace where no isolation is in effect. Any process reading this for a container process should see a non-identity mapping if user namespace isolation is correctly configured.
