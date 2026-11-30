# Solution — Build a Container by Hand

## Step 1: Setup

```bash
bash courses/course-44-linux-kernel/challenges/02-build-a-container-by-hand/setup.sh
```

## Step 2: Terminal 1 — Enter container and create namespaces

```bash
docker exec -it dojo-kernel-container bash
```

Create new mnt, pid, net, uts namespaces:

```bash
unshare --mount --pid --net --uts --fork --mount-proc /bin/bash
```

You are now in a new bash shell with isolated namespaces. Confirm:

```bash
ls -la /proc/self/ns/
# pid inode will differ from host /proc/1/ns/pid
readlink /proc/self/ns/pid
readlink /proc/1/ns/pid
```

## Step 3: Terminal 1 — Bind-mount and pivot_root

```bash
# Bind-mount the rootfs onto itself (required before pivot_root)
mount --bind /opt/dojo-rootfs /opt/dojo-rootfs

# Enter the future root
cd /opt/dojo-rootfs

# Ensure old_root dir exists
mkdir -p old_root

# Swap the root
pivot_root . old_root

# Navigate to new root
cd /

# Unmount and remove the old root
umount -l /old_root
rmdir /old_root

# Mount proc in the new root
mount -t proc proc /proc

# Verify filesystem isolation
ls /
# Should show only: bin sbin lib lib64 proc sys dev tmp etc
```

Set the hostname in the UTS namespace:

```bash
hostname dojo-container
hostname
```

## Step 4: Terminal 2 — Find the unshare PID and configure cgroup

Open a second terminal into the host:

```bash
docker exec -it dojo-kernel-container bash
```

Find the PID of the unshare bash process:

```bash
# Method: compare pid namespace inodes
HOST_PID_NS=$(readlink /proc/1/ns/pid)
for pidpath in /proc/[0-9]*/ns/pid; do
  PROCESS_PID=$(echo "$pidpath" | grep -oE '[0-9]+')
  NS=$(readlink "$pidpath" 2>/dev/null || true)
  if [ -n "$NS" ] && [ "$NS" != "$HOST_PID_NS" ]; then
    echo "PID $PROCESS_PID is in a different PID namespace: $NS"
  fi
done
```

Pick the PID of the bash process in the new namespace (not pid 1). Then:

```bash
# Create the cgroup
mkdir -p /sys/fs/cgroup/dojo-container

# Enable cpu controller
echo "+cpu" >> /sys/fs/cgroup/cgroup.subtree_control 2>/dev/null || true

# Move the unshare process into the cgroup
# Replace 12345 with the actual PID you found above
echo 12345 > /sys/fs/cgroup/dojo-container/cgroup.procs

# Verify it was moved
cat /sys/fs/cgroup/dojo-container/cgroup.procs

# Set CPU cap: 50ms per 100ms period = 50% of one CPU
echo "50000 100000" > /sys/fs/cgroup/dojo-container/cpu.max

# Confirm
cat /sys/fs/cgroup/dojo-container/cpu.max
# Output: 50000 100000
```

## Step 5: Verify from your Mac

```bash
bash courses/course-44-linux-kernel/challenges/02-build-a-container-by-hand/verify.sh
```

Expected output:
```
=== Verifier: Build a Container by Hand ===

[1/4] Checking container is running...
      PASS: container is running
[2/4] Checking for multiple PID namespaces...
      PASS: found 2 distinct PID namespaces (unshare worked)
[3/4] Checking /sys/fs/cgroup/dojo-container/ exists...
      PASS: cgroup directory exists
[4/4] Checking cpu.max is set to a real limit...
      PASS: cpu.max = '50000 100000' (not unlimited)

All checks passed!

Flag: KUBE{pivot_root_is_the_real_chroot}
```

## Troubleshooting

**"pivot_root: Invalid argument"** — The directory must be a mount point. Make sure
you ran `mount --bind /opt/dojo-rootfs /opt/dojo-rootfs` before `pivot_root`.

**"pivot_root: Operation not permitted"** — Must be in a mount namespace. Make sure
you used `--mount` in the unshare command.

**"cpu controller not found"** — The cpu controller may not be enabled in the root
cgroup. Try:
```bash
cat /sys/fs/cgroup/cgroup.controllers    # what's available
cat /sys/fs/cgroup/cgroup.subtree_control  # what's enabled
echo "+cpu" > /sys/fs/cgroup/cgroup.subtree_control
```
