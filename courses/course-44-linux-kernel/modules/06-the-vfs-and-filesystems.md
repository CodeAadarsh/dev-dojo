# Module 6: The VFS and Filesystems

In 2019, a Kubernetes cluster at a large fintech OOM-killed several pods because overlayfs copy-up operations on startup were creating unexpected I/O and memory pressure. Every pod starting from a large base image triggered copy-up for `/etc/hosts`, `/etc/resolv.conf`, and log files — each copy-up reads the full file into page cache attributed to the container's cgroup, then writes to the upper layer. With 50 pods starting simultaneously, the writeback queue saturated. Understanding VFS and overlayfs mechanics is prerequisite for diagnosing container storage pathologies.

---

## VFS Object Hierarchy

Linux VFS provides a uniform interface over heterogeneous filesystems (ext4, xfs, tmpfs, overlayfs, procfs). The abstraction hierarchy:

```text
mount (struct vfsmount + struct mount)
   |
   v
superblock (struct super_block)
   |  -- one per mounted filesystem instance
   |  -- holds: s_blocksize, s_op (super_operations), s_root
   |
   v
inode (struct inode)
   |  -- one per file/dir/symlink, identified by (device, inode number)
   |  -- holds: i_mode, i_uid, i_gid, i_size, i_atime/mtime/ctime
   |  -- i_op: inode_operations (lookup, create, mkdir, link, getattr)
   |
   v
dentry (struct dentry)
   |  -- maps name component → inode, cached in dcache
   |  -- d_name, d_parent, d_inode, d_flags
   |  -- negative dentry: d_inode = NULL (caches "file does not exist")
   |
   v
file (struct file)
      -- one per open file description (not per fd — dup() shares)
      -- f_pos (seek position), f_flags (O_RDONLY etc.), f_op (file_operations)
      -- points to: f_path (dentry + vfsmount), f_inode (cached)

File Descriptor Table (per-process)
   fd[0] → struct file → dentry → inode
   fd[1] → struct file → dentry → inode
   fd[3] → struct file   <-- dup(1); same struct file, same f_pos
   fd[4] → struct file   <-- open() same path; different struct file, independent f_pos
```

The dentry cache (dcache) is critical for path resolution performance. `d_lookup()` traverses the dcache. A cache miss requires calling `inode->i_op->lookup()` which may involve disk I/O. Under heavy file creation/deletion workloads, dcache pressure causes slab reclaim (`dentry` slab objects grow; check `slabtop`).

---

## OverlayFS Layer Stack

Container images are overlayfs mounts. Docker/containerd stacks readonly image layers as `lowerdir`, the container's writable layer as `upperdir`, and presents a unified `merged` view.

```text
Container view (merged):
  /etc/nginx/nginx.conf   <-- read from lowerdir (image layer)
  /etc/hosts              <-- read from upperdir (copy-up happened at container start)
  /var/log/nginx/         <-- writes go to upperdir directly

overlayfs mount:
  mount -t overlay overlay \
    -o lowerdir=/var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/5/fs:\
       /var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/4/fs:\
       /var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/3/fs,\
       upperdir=/var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/6/fs,\
       workdir=/var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/6/work \
    /run/containerd/io.containerd.runtime.v2.task/k8s.io/<cid>/rootfs

Layer stack (top = highest priority in lookup):
  ┌─────────────────────────────────────────────────────────────┐
  │  upperdir  (writable: container's ephemeral layer)          │
  │  /snapshots/6/fs: nginx.conf (copy-up), /var/log/ (new)    │
  ├─────────────────────────────────────────────────────────────┤
  │  lowerdir[0] (image layer 5, topmost read-only)             │
  │  contains: /usr/bin/nginx, /etc/nginx/nginx.conf            │
  ├─────────────────────────────────────────────────────────────┤
  │  lowerdir[1] (image layer 4)                                │
  │  contains: /usr/lib/, /lib/x86_64-linux-gnu/               │
  ├─────────────────────────────────────────────────────────────┤
  │  lowerdir[2] (image layer 3: base OS)                       │
  │  contains: /bin, /etc/passwd, /etc/hosts                    │
  └─────────────────────────────────────────────────────────────┘

workdir: internal scratch directory for atomic copy-up operations
         (kernel uses this to stage the copy before moving to upperdir)
```

Copy-up semantics: when a process writes to a file that exists only in lowerdir:
1. Kernel detects write to lower-origin inode via overlayfs `ovl_copy_up()`
2. Creates parent directory path in upperdir (if not present)
3. Copies entire file from lowerdir to workdir
4. Atomically renames workdir file to upperdir path
5. Updates dentry to point to upperdir inode
6. Write proceeds on upperdir copy

The latency hit is proportional to file size. Writing one byte to a 50 MB binary triggers a 50 MB copy-up. This is why startup latency for containers that touch large image files (JVM, Python interpreters) is noticeable.

```bash
# See overlayfs mount from inside kind node
docker exec kind-control-plane \
  grep overlay /proc/mounts | head -3
```

```
overlay /run/containerd/io.containerd.runtime.v2.task/k8s.io/abc123/rootfs
overlay rw,relatime,lowerdir=/snapshots/5/fs:/snapshots/4/fs:/snapshots/3/fs,
upperdir=/snapshots/6/fs,workdir=/snapshots/6/work 0 0
```

---

## Mount Propagation Peer Groups

Mount propagation controls whether a mount/unmount event in one namespace is visible in others. This is what makes container rootfs isolation work, and what `hostPath` volumes violate.

```text
Propagation modes and peer group behavior:

  MS_SHARED (shared:N):
    Mount event propagates to all peers in peer group N
    AND to all slaves of those peers.
    Containers with --mount=shared can break each other.

  MS_SLAVE (master:N):
    Receives propagation FROM peer group N (the master).
    Does NOT propagate back to master or other slaves.
    Kubernetes hostPath mounts use slave propagation:
    host sees nothing; container sees host mounts.

  MS_PRIVATE:
    No propagation in either direction.
    Default for new mount namespaces (containers).
    Mounts inside container are invisible to host.

  MS_UNBINDABLE:
    MS_PRIVATE + cannot be bind-mounted into another namespace.

Example: container rootfs isolation
  host mount namespace:
    /                  shared:1
    /var/lib/kubelet   shared:2

  container mount namespace (cloned, then MS_PRIVATE applied):
    /                  private   <-- no propagation to host
    /etc/hosts         private   <-- bind-mount from host, slave:2
      (slave: container sees future host mounts under /var/lib/kubelet,
       but new mounts in container don't appear on host)
```

```bash
# Read mount propagation from /proc/self/mountinfo
docker run --rm ubuntu:24.04 cat /proc/self/mountinfo | head -5
```

```
22 1 8:1 / / rw,relatime shared:1 - ext4 /dev/sda1 rw
23 22 0:20 / /proc rw,nosuid,nodev,noexec,relatime shared:12 - proc proc rw
24 22 0:21 / /sys rw,nosuid,nodev,noexec,relatime shared:2 - sysfs sysfs rw
25 22 0:5  / /dev rw,nosuid,relatime shared:8 - devtmpfs devtmpfs rw
```

Field format: `mountid parentid major:minor root mountpoint mountoptions [optional-fields] - fstype source superoptions`

- `shared:1` → member of peer group 1, shared propagation
- `master:3` → slave to peer group 3
- `peer:5` → peer-only (MS_SHARED without also being a slave)
- No optional field → MS_PRIVATE

```bash
# Find all shared mounts on host
docker exec kind-control-plane \
  grep 'shared:' /proc/self/mountinfo | wc -l

# Find mounts that are slaves (host mounts visible in container)
docker run --rm ubuntu:24.04 \
  grep 'master:' /proc/self/mountinfo
```

---

## Bind Mounts

A bind mount creates a new mount entry in the mount table that points to the same inode and superblock as the source, but under a different path.

```bash
# Classic bind mount
mount --bind /data/app /container/app
# /container/app now shows same files as /data/app
# Same inode numbers: stat /data/app/file.txt == stat /container/app/file.txt

# Bind-mount a single file (Kubernetes ConfigMap volume mechanism)
mount --bind /etc/app-config.yaml /container/etc/config.yaml

# Recursive bind mount (also binds sub-mounts)
mount --rbind /data /container/data
```

Kubernetes volumes work via bind mounts orchestrated by the kubelet:
1. kubelet calls the CSI driver to provision/attach the volume
2. CSI driver formats and mounts the device to a kubelet-managed path
3. kubelet bind-mounts that path into the container's rootfs via `MountSensitiveWithFlags`
4. The container namespace sees the volume as a local path

---

## fsync, fdatasync, and I/O Durability

```text
write() → page cache (dirty) → (writeback eventually) → disk

fsync(fd):
  1. flush dirty pages for this file from page cache → disk
  2. wait for journal commit (ext4) or barrier (xfs)
  3. flush disk write cache (if not volatile)
  returns only when data is durable

fdatasync(fd):
  Same as fsync() but skips metadata updates (atime, mtime)
  UNLESS the metadata change is required to retrieve the data
  (e.g., file size change IS flushed; mtime is NOT)
  Lower overhead for append workloads (databases, WAL)

O_DIRECT:
  Bypasses page cache entirely; write goes direct to block layer
  Requires 512-byte aligned buffers and offsets
  Used by databases (Postgres, MySQL innodb_flush_method=O_DIRECT)
  Downside: no readahead, no page cache sharing

O_SYNC:
  Each write() call behaves like write() + fsync()
  High per-operation overhead; prefer fdatasync() on close
```

---

## io_uring vs AIO vs Synchronous I/O

```text
Synchronous I/O (read/write syscalls):
  Process → syscall → kernel copy → process resumes
  Simple; fine for most workloads; thread-per-connection scales poorly

POSIX AIO (aio_read/aio_write):
  Actually synchronous on most Linux filesystems (uses thread pool internally)
  True async only on O_DIRECT+O_NONBLOCK paths
  Avoided in production; unpredictable behavior

io_uring (Linux 5.1+, 2019):
  Shared ring buffers (SQ: submission queue, CQ: completion queue) in mmap'd memory
  Zero syscall path: submit and complete without entering kernel (IORING_SETUP_SQPOLL)
  Supports: read, write, fsync, send, recv, accept, connect, timeout, splice

  SQ Ring (userspace writes):
    [sqe][sqe][sqe]...  -- io_uring_sqe: opcode, fd, buf, offset, len, flags

  CQ Ring (kernel writes):
    [cqe][cqe][cqe]...  -- io_uring_cqe: user_data, res (return value), flags

  io_uring_submit() batches SQEs; io_uring_wait_cqe() harvests completions
  Throughput: 10-20x over epoll for file I/O at high QPS
```

```bash
# Check io_uring support in kernel
docker run --rm ubuntu:24.04 \
  grep -r CONFIG_IO_URING /boot/config-$(uname -r) 2>/dev/null || \
  grep io_uring /proc/filesystems
```

---

## I/O Schedulers and blk-mq

```bash
# Check scheduler for a block device
docker exec kind-control-plane \
  cat /sys/block/sda/queue/scheduler
# [mq-deadline] kyber bfq none

# Check queue depth
docker exec kind-control-plane \
  cat /sys/block/sda/queue/nr_requests
```

`none` (noop): no reordering; pass requests directly to driver. Best for NVMe SSDs with their own internal scheduler.
`mq-deadline`: deadline scheduling per-queue; prevents request starvation. Good for mixed read/write HDDs.
`bfq` (Budget Fair Queueing): per-process I/O bandwidth fairness; best for desktop/interactive. Too much overhead for server workloads.
`kyber`: multi-queue latency-aware; targets configurable latency budgets.

For Kubernetes on NVMe: `none` or `mq-deadline`. For cloud VMs with network block storage (EBS, PD): `none` (latency is dominated by network, not scheduling).

---

## Debugging

### Scenario 1: Container writes failing with ENOSPC but df shows space available

```bash
# Check inode exhaustion (overlayfs creates many small files = inode pressure)
docker exec kind-control-plane \
  df -i /var/lib/containerd
# Filesystem     Inodes   IUsed  IFree IUse%
# /dev/sda1     1310720  1310720     0  100%

# Find the inode hog
docker exec kind-control-plane \
  find /var/lib/containerd -xdev -type f | wc -l

# Fix: tune inode ratio at mkfs time (too late) or mount tmpfs for high-churn paths
```

### Scenario 2: `stat` on a file shows stale size; application sees wrong data

```bash
# Check if page cache has unflushed dirty data
docker run --rm ubuntu:24.04 bash -c \
  'dd if=/dev/urandom of=/tmp/test bs=1M count=10 &
   sleep 0.1
   grep -A5 "test" /proc/self/fdinfo/3 2>/dev/null || \
   cat /proc/meminfo | grep Dirty'

# Force cache drop (dangerous in production; for debugging only)
docker exec kind-control-plane bash -c \
  'sync && echo 3 > /proc/sys/vm/drop_caches'
```

### Scenario 3: Identify which layer a file lives in (overlayfs)

```bash
# From inside a running container: check if file is from upper or lower layer
# Upper layer file has different device number
docker exec <container> stat -c '%d %i %n' /etc/nginx/nginx.conf

# From host: compare device numbers
docker exec kind-control-plane bash -c \
  'stat /run/containerd/.../rootfs/etc/nginx/nginx.conf
   stat /snapshots/5/fs/etc/nginx/nginx.conf'
# Same inode + device = lower (not yet copied up)
# Different device = upper (already copied up or created in container)
```

### Scenario 4: Slow container startup traced to copy-up

```bash
# Enable overlayfs debug events via ftrace
docker exec kind-control-plane bash -c \
  'echo 1 > /sys/kernel/debug/tracing/events/overlay/enable
   cat /sys/kernel/debug/tracing/trace_pipe &
   # start container
   sleep 5
   kill %1
   echo 0 > /sys/kernel/debug/tracing/events/overlay/enable'
```

---

## Checkpoint

**Q1: A container's `/etc/resolv.conf` has `private` propagation in mountinfo but the host's `/etc/resolv.conf` changes are reflected in the container. Explain.**

A: The container's `/etc/resolv.conf` is a bind mount (Kubernetes writes the actual DNS config), not a propagated copy. `kubelet` bind-mounts the generated resolv.conf file from the pod's scratch directory into the container's rootfs. Because it's a bind mount to the same inode, the container always reads the current content of that inode — there's no propagation happening, just shared inode access. If you want isolation, you'd need a file copy, not a bind mount.

**Q2: `df` shows 80% disk usage on a Kubernetes node and you want to find which image layers are largest. Walk through the commands.**

A: The correct path: `du -sh /var/lib/containerd/io.containerd.snapshotter.v1.overlayfs/snapshots/*/fs | sort -rh | head -20` to find large snapshot layers. Cross-reference with `ctr -n k8s.io images ls` and `ctr -n k8s.io snapshots list` to map snapshot IDs to image names. For Docker: `docker system df -v` shows per-image layer sizes. The key insight is that layers are content-addressed and shared between images; actual disk usage requires summing unique layers, not all layers.

**Q3: Why does `O_DIRECT` require page-aligned buffers, and what happens if you violate this?**

A: `O_DIRECT` bypasses the page cache and issues I/O directly to the block layer. The block layer interacts with hardware using DMA, which typically requires buffers aligned to the filesystem block size (commonly 512 bytes or 4096 bytes). The kernel cannot add alignment padding without an extra copy, which would defeat the purpose of O_DIRECT. If you pass a misaligned buffer, `read()` or `write()` returns `EINVAL`. Databases like PostgreSQL allocate aligned buffers via `posix_memalign()` specifically for direct I/O paths.

**Q4: Explain how Kubernetes ConfigMap volume mounts avoid copy-up overhead.**

A: ConfigMap volumes use `tmpfs` mounted at the volume path, not overlayfs. The kubelet writes ConfigMap keys as files into a tmpfs path, then bind-mounts that tmpfs path into the container. Since the files live on tmpfs (upperdir equivalent), there's no overlayfs lower layer involved — no copy-up can occur. Only files accessed from the original image layers (the overlayfs lower dirs) trigger copy-up. This is why ConfigMap volumes don't exhibit the first-write latency of image files.

**Q5: A process does `write(); close()` with no explicit `fsync()`. Power is cut 500ms later. Under what conditions is the data durable?**

A: Under no guaranteed conditions without `fsync()`. `write()` only marks pages dirty in page cache. `close()` flushes the file's size metadata to inode but does NOT trigger disk writeback of the data pages. The dirty pages remain in page cache until `pdflush`/`kworker` runs (driven by `dirty_expire_centisecs`, default 3000ms = 30s), or until memory pressure triggers writeback. Even if writeback ran, the disk's volatile write cache may not have committed the data. For durability: `fsync()` before `close()`, or use a journal/WAL pattern that only acknowledges after `fdatasync()`.
