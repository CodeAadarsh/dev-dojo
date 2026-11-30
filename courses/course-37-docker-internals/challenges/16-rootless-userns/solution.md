# Solution: Rootless Userns

## Step 1 — Enter the privileged container

```bash
docker exec -it dojo-userns bash
```

## Step 2 — Find the user-namespace process PID

The setup script stored the PID in `/tmp/userns-pid`:

```bash
NS_PID=$(cat /tmp/userns-pid)
echo "User-namespace process PID: $NS_PID"
```

## Step 3 — Read the uid_map

This is the core of the challenge:

```bash
cat /proc/$NS_PID/uid_map
```

Output:
```
         0      65534          1
```

The three columns mean:
- Column 1: UID range start **inside** the user namespace (0 = root)
- Column 2: UID range start **outside** the user namespace (65534 = nobody)
- Column 3: Length of the mapped range (1 = only one UID)

Translation: uid 0 (root) inside this process's user namespace is uid 65534 (nobody) from the perspective of any process outside that namespace.

## Step 4 — Verify from outside the namespace

Check the gid_map too:

```bash
cat /proc/$NS_PID/gid_map
# 0  65534  1  (same pattern for group IDs)
```

Check what the process looks like from the outer perspective:

```bash
# List processes with their UIDs from the outer perspective
ps aux | grep $NS_PID
# Output shows UID = 65534 (nobody) for this process
```

## Step 5 — Read the flag

```bash
cat /tmp/secret
# KUBE{root_in_container_is_nobody_on_host}
```

**Flag:** `KUBE{root_in_container_is_nobody_on_host}`

---

## What just happened — the full kernel path

```
unshare --user --map-root-user -- bash
   │
   ▼
kernel: clone(CLONE_NEWUSER)          # creates a new user namespace
kernel: writes uid_map = "0 65534 1"  # via /proc/self/uid_map
kernel: child process believes uid=0  # getuid() returns 0
   │
   ▼ child writes /tmp/secret as "root" (uid 0 inside namespace)
   │
   ▼ but on the host filesystem, the file is owned by uid 65534 (nobody)
```

The file `/tmp/secret` on the shared filesystem is owned by uid 65534 from the kernel's perspective, but the process that wrote it thought it was root. This is the core of user namespace isolation.

---

## Attacker's View

From an attacker's perspective, user namespace rootless containers are significantly harder to escalate from:

1. **No real root** — even with full container root privileges, `setuid` programs on the host don't execute as real root (the kernel checks the host UID)
2. **No CAP_SYS_ADMIN** in the outer namespace — cannot remount the host filesystem, change system parameters, or load kernel modules
3. **Files owned by nobody** — any dropped implant has no meaningful filesystem persistence

A container escape from a rootless container lands you as uid 65534 (nobody). Without a separate privilege escalation vulnerability, you're stuck.

---

## Hardening Preview

**Production rootless Docker setup (`/etc/docker/daemon.json`):**

```json
{
  "userns-remap": "dockremap"
}
```

Then in `/etc/subuid` and `/etc/subgid`:
```
dockremap:100000:65536
```

Now every container's root (uid 0) maps to uid 100000 on the host. Even if an attacker escapes, they land as an unprivileged uid 100000 user.

**Kubernetes (1.25+):**

```yaml
spec:
  hostUsers: false   # enables user namespace for the pod
```

The kubelet automatically allocates a unique UID range for each pod from the system's subuid pool.

---

## Alternative Exploration: The /proc Self View

Inside the user-namespace process itself:

```bash
# Enter the user namespace interactively
unshare --user --map-root-user -- bash

# Inside the user namespace:
id
# uid=0(root) gid=0(root) groups=0(root),65534(nogroup) — thinks it's root!

cat /proc/self/uid_map
# 0  65534  1  — but the kernel knows the truth

# Try something only real root can do:
mount -t tmpfs tmpfs /mnt
# mount: /mnt: permission denied  — kernel sees through the illusion
```

The process cannot perform privileged operations that require real root (CAP_SYS_ADMIN in the initial namespace). The user namespace gives it root privileges *only within its own namespace* — which covers things like owning files and processes within that namespace, but nothing that escapes to the host.
