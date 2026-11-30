# Solution — Challenge 05: Mount Propagation Trap

## Step 1: Enter the container

```bash
docker exec -it dojo-kernel-mount bash
```

## Step 2: Read the hint

```bash
cat /etc/dojo-mount-hint
```

Output explains the scenario: one tmpfs mount is MS_SHARED, one is MS_PRIVATE. The flag is only on the shared one.

## Step 3: Inspect /proc/self/mountinfo

```bash
cat /proc/self/mountinfo | grep '/opt/'
```

You'll see two lines. Example output:

```
347 320 0:68 / /opt/private-vol rw,relatime - tmpfs tmpfs rw
348 320 0:69 / /opt/shared-vol rw,relatime shared:5 - tmpfs tmpfs rw
```

The key difference:
- `/opt/private-vol` — no propagation tag between the mount options and the `-` separator. This means MS_PRIVATE.
- `/opt/shared-vol` — has `shared:5` in the optional fields. This is MS_SHARED, peer group 5.

## Step 4: Read the flag

```bash
cat /opt/shared-vol/secret/flag.txt
```

Output:
```
KUBE{shared_propagation_or_invisible}
```

## Why this works

The `/opt/shared-vol` tmpfs was created with `mount --make-shared` after mounting. Any bind mount created on top of it will propagate bidirectionally to peer mounts in group 5. If a child mount namespace (such as a container) has this mount with propagation, new mounts under `/opt/shared-vol` on the host appear inside the container automatically.

The `/opt/private-vol` tmpfs was created with `mount --make-private`. It is completely isolated. No events flow in or out. If the cert rotation scenario used this mount point, the container would forever see only what existed at namespace creation time.

## grep shortcut

```bash
# One-liner to find shared mounts directly
grep 'shared:' /proc/self/mountinfo | awk '{print $5}'
```

This prints just the mountpoints that have MS_SHARED — in this challenge, it prints `/opt/shared-vol`. Then:

```bash
cat /opt/shared-vol/secret/flag.txt
```
