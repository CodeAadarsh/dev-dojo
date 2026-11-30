# Challenge 07 — Page Cache Detective

## Incident Report

**Time:** 02:30 UTC  
**Severity:** PagerDuty alert: "Node memory critical — 95% used"  
**On-call response:** SRE wanted to restart all pods to free memory  
**Actual state:** Available memory was 1.6GB — no action needed

The alert fired because `MemFree` (completely unused RAM) was near zero. The monitoring query was wrong: it used `MemFree` instead of `MemAvailable`. The 94% "usage" was almost entirely page cache: a log-tailing sidecar had read through 8GB of compressed logs over 6 hours, filling the kernel's page cache. The application pods were using 400MB total. An SRE who panicked and restarted pods would have caused a real outage.

Knowing the difference between `MemFree` and `MemAvailable`, and between RSS and page cache, is on-call survival knowledge.

---

## Background: The Linux Page Cache

The Linux kernel aggressively uses free RAM to cache disk I/O. When you read a file, the kernel reads it into RAM (page cache) and keeps it there. Subsequent reads come from RAM, not disk — orders of magnitude faster. When the system needs memory for a process, the kernel evicts page cache pages (they can always be re-read from disk).

This means:
- `MemFree` near zero is normal and expected on a busy system
- It does not indicate memory pressure
- `MemAvailable` is the correct metric for "can I start another process"

### /proc/meminfo — Key Fields

```
MemTotal:       8192000 kB   # Physical RAM
MemFree:          12288 kB   # Completely unused pages
MemAvailable:  1638400 kB   # Available without swapping (includes reclaimable cache)
Buffers:          16384 kB   # Block device I/O buffers
Cached:         6291456 kB   # Page cache (file-backed, reclaimable)
SwapCached:         0   kB   # Swap cache (pages on swap that are also in RAM)
Active:         1024000 kB   # Recently used pages (less likely to be reclaimed)
Inactive:       5267456 kB   # Less recently used (candidates for reclaim)
Active(anon):    512000 kB   # Anonymous active (process heap/stack)
Inactive(anon):    1024 kB   # Anonymous inactive
Active(file):    512000 kB   # File-backed active
Inactive(file): 4755456 kB   # File-backed inactive (most page cache lives here)
```

### MemAvailable calculation

`MemAvailable` is computed by the kernel as an estimate of how much memory can be reclaimed without swapping. It includes:

- `MemFree`
- Reclaimable page cache (minus a watermark reserve)
- Reclaimable slab memory (dentries, inodes)

The key insight: **page cache (shown as `Cached:`) is reclaimable**. It counts as "available" memory even though it's technically "used". This is why `free -h` shows separate `used`, `free`, `shared`, `buff/cache`, and `available` columns — the `available` column is what matters.

```
$ free -h
              total        used        free      shared  buff/cache   available
Mem:          7.8Gi       1.2Gi        12Mi       128Mi       6.6Gi       6.4Gi
```

Here: `free` = 12Mi but `available` = 6.4Gi. The 6.6Gi in buff/cache is almost entirely reclaimable page cache.

---

## Background: RSS, PSS, USS, and smaps

For a process, "how much memory is it using" is not a single number. The kernel tracks several different quantities.

### VmRSS — Resident Set Size

The total number of pages currently in RAM for this process. Includes:

- `RssAnon`: anonymous memory (heap allocations, stack, mmap'd anonymous regions). This is memory the process truly owns — it cannot be reclaimed without swapping.
- `RssFile`: file-backed memory (mmap'd files, shared libraries). The kernel can reclaim these by writing them back to their backing file or simply discarding clean pages.
- `RssShmem`: shared memory (tmpfs, SysV shm).

Visible in `/proc/<pid>/status`:

```
VmRSS:    35840 kB    # total RSS
RssAnon:  30720 kB    # anonymous (heap/stack)
RssFile:   5120 kB    # file-backed (shared libs, mmap'd files)
RssShmem:     0 kB    # shared memory
```

### PSS — Proportional Set Size

PSS distributes shared pages proportionally among all processes that map them. If a 4MB shared library is mapped by 4 processes, each process's PSS includes 1MB for that library. PSS is a fairer measure of per-process cost but requires reading `/proc/<pid>/smaps` and summing the PSS field.

### USS — Unique Set Size

USS counts only pages that are exclusively mapped by this process. It's the memory that would be freed if this process exited. USS = RSS - shared pages.

### /proc/<pid>/smaps

smaps provides a per-mapping breakdown of a process's memory:

```
7f8b40000000-7f8b42000000 rw-p 00000000 00:00 0
Size:               32768 kB    # Virtual size
KernelPageSize:         4 kB
MMUPageSize:            4 kB
Rss:                30720 kB    # Pages currently in RAM
Pss:                30720 kB    # Proportional (private anon => same as Rss)
Pss_Dirty:          30720 kB
Shared_Clean:           0 kB
Shared_Dirty:           0 kB
Private_Clean:          0 kB
Private_Dirty:      30720 kB    # Modified private (anon) pages
Referenced:         30720 kB
Anonymous:          30720 kB    # Anonymous pages (no file backing)
```

For this challenge, `/proc/<pid>/status` is enough. `RssAnon` tells you exactly how much heap/stack the application allocated.

---

## How the Kernel Reclaims Page Cache

When a process allocates memory and free RAM is low, the kernel's `kswapd` daemon wakes up and reclaims pages:

1. **Scan inactive file-backed pages** — pages in the LRU inactive list that haven't been accessed recently. Dirty pages must be written to disk first; clean pages are discarded.
2. **Scan inactive anonymous pages** — if swap is configured, these get written to swap. If no swap, the kernel can't reclaim them and must OOM-kill a process instead.
3. **Watermarks**: the kernel maintains three watermarks per NUMA zone: `min`, `low`, `high`. Direct reclaim starts below `low`. `kswapd` runs until the zone reaches `high`. Critical allocation failures happen below `min`.

Page cache is cheap to reclaim. Anonymous memory is expensive (requires swap). An SRE who sees `MemFree` near zero but `MemAvailable` high should not panic — the kernel is using RAM efficiently.

---

## Discovery Path

```
1. Enter the container
   docker exec -it dojo-kernel-pagecache bash

2. Run free -h to see the overall picture
   free -h
   # You'll see: used ~182MB, free ~12MB, buff/cache ~150MB, available ~1.6GB

3. Check /proc/meminfo for details
   cat /proc/meminfo
   # Cached: will show ~153600 kB (150MB page cache from cache-bait.bin)
   # MemAvailable >> MemFree

4. Read the hint
   cat /etc/dojo-memory-hint

5. Find the application PID
   cat /run/app.pid

6. Check its memory breakdown
   PID=$(cat /run/app.pid)
   cat /proc/$PID/status | grep -E 'VmRSS|RssAnon|RssFile'
   # VmRSS:    30720 kB   (approx)
   # RssAnon:  30720 kB   (the 30MB bytearray)
   # RssFile:    512 kB   (python runtime libs)

7. Read the flag
   cat /root/.dojo/psi-evidence.txt
```

---

## Key Takeaway

When debugging memory on Linux:

| Metric | Source | Meaning |
|--------|--------|---------|
| `MemFree` | /proc/meminfo | Completely idle RAM. Near-zero is normal. |
| `MemAvailable` | /proc/meminfo | Truly available. Use this in alerts. |
| `Cached:` | /proc/meminfo | Page cache. Reclaimable. Not "used" by apps. |
| `RssAnon` | /proc/<pid>/status | Process's true memory footprint. |
| `RssFile` | /proc/<pid>/status | Reclaimable file-backed pages. |

Production alerts should use `(MemTotal - MemAvailable) / MemTotal > 0.9` not `MemFree / MemTotal < 0.1`.
