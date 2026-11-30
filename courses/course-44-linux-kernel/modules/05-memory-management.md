# Module 5: Memory Management

In 2021, a Cloudflare incident caused ~24-hour degraded performance on their edge nodes. Root cause: Transparent Huge Pages (THP) enabled globally caused the kernel to defragment memory (`khugepaged`) at inopportune moments, stalling page faults for 100ms+. The fix was `echo madvise > /sys/kernel/mm/transparent_hugepage/enabled`. Memory management is not abstract theory — it determines whether your pods OOM at 2 AM or not.

This module walks the full path from virtual address to physical page, through reclaim waterfalls, cgroup accounting, and OOM scoring.

---

## The 4-Level Page Table Walk

x86-64 Linux uses a 4-level page table (5-level on systems with `CONFIG_X86_5LEVEL`, but 4 is the common case). Every process has a root page table address stored in `CR3`.

```text
Virtual Address (48 bits used):
 Bit:  47    39 38    30 29    21 20    12 11      0
       [PGD idx][PUD idx][PMD idx][PTE idx][page offset]
         9 bits   9 bits   9 bits   9 bits    12 bits

CR3 register
   |
   v
PGD (Page Global Directory)   <-- 512 entries x 8 bytes = 4 KB page
   | [bits 47:39]
   v
PUD (Page Upper Directory)    <-- 512 entries x 8 bytes = 4 KB page
   | [bits 38:30]
   v
PMD (Page Middle Directory)   <-- 512 entries x 8 bytes = 4 KB page
   | [bits 29:21]
   v
PTE (Page Table Entry)        <-- 512 entries x 8 bytes = 4 KB page
   | [bits 20:12]
   v
Physical Page Frame           <-- 4 KB page
   + [bits 11:0] page offset
   = Physical Address
```

A PTE is 64 bits. The layout matters for understanding `smaps` flags and memory protection:

```text
PTE bit layout (x86-64):
  Bit 63   : NX (No-Execute) — prevents code execution from this page
  Bits 51:12: Physical Frame Number (PFN)
  Bit 11   : (available for OS use)
  Bit 8    : Global — not flushed from TLB on CR3 load (kernel pages)
  Bit 7    : Page Size — set means this PTE points to a 2MB page (huge page)
  Bit 6    : Dirty — CPU sets this when page is written
  Bit 5    : Accessed — CPU sets this on first access, kswapd reads this
  Bit 4    : PCD (Page Cache Disable)
  Bit 3    : PWT (Page Write-Through)
  Bit 2    : User — allows ring-3 access; clear = kernel-only
  Bit 1    : Writable — 0 means read-only (CoW pages start here)
  Bit 0    : Present — 0 triggers a page fault
```

TLB (Translation Lookaside Buffer) caches recent VA→PA translations. `INVLPG` flushes one entry. `CR3` reload (context switch) flushes all non-global entries. TLB misses require the full 4-level walk, which is why large pages (2MB PMD-level, 1GB PUD-level) reduce TLB pressure drastically for memory-intensive workloads.

---

## Demand Paging: Page Fault to Physical Frame

The kernel never backs a virtual address with a physical page until it's touched. `mmap()`/`malloc()` just updates page table metadata; physical pages arrive on fault.

```text
Process accesses VA 0x7f3a00001234
        |
        | PTE.Present = 0
        v
   CPU raises #PF exception
        |
        v
   do_page_fault() [arch/x86/mm/fault.c]
        |
        v
   __handle_mm_fault()
        |
        +-- vma lookup: find the vma covering this VA
        |
        +-- fault_flags: FAULT_FLAG_WRITE? FAULT_FLAG_USER?
        |
        v
   handle_pte_fault()
        |
        +-- if PTE = 0 AND vma is file-backed: do_fault() → filemap_fault()
        |      reads from page cache (or disk if not cached)
        |
        +-- if PTE = 0 AND vma is anonymous: do_anonymous_page()
        |      alloc_page() → zeroed page → PTE set Present|User|Writable
        |
        +-- if PTE != 0 AND Present = 0: swap_in (do_swap_page)
        |      read from swap device → alloc_page → copy → PTE updated
        |
        +-- if Present = 1 AND Write fault AND !Writable: CoW
               alloc_page → copy → PTE updated to Writable | Dirty
```

This path explains why `mmap` is faster than `read()` for large files at first touch: `read()` copies kernel page cache → user buffer (2 copies); `mmap` maps the page cache page directly into the process VA space (0 extra copies). Both share the same underlying page cache.

---

## Page Cache: The Unified Buffer

The page cache is the single backing store for file I/O in Linux. `read()`, `write()`, and `mmap()` all go through it.

```text
read(fd, buf, n):                    mmap(fd, ...):
   |                                    |
   v                                    v
vfs_read()                          mmap_region() → vma created
   |                                    |
   v                                    | (on first access, page fault)
filemap_read()                          v
   |                                do_fault() → filemap_fault()
   v                                    |
find_get_page()                         v
   |                               find_or_create_page()
   | (miss)                             |
   v                                    | (miss: read from disk)
page_cache_alloc()                      v
   |                               page_cache_alloc() → readpage()
   v                                    |
readpage() → submit_bio()               v
   |                               page inserted into page cache
   v                               PTE set → process continues
page inserted into radix/xarray tree
   |
   v
copy_page_to_iter() → user buffer
```

Writeback is lazy. `write()` marks the page dirty (PTE.Dirty = 1, page flag PG_dirty). `pdflush`/`kworker` flushes dirty pages when:
- Dirty ratio exceeds `vm.dirty_ratio` (hard limit, synchronous stall)
- Background ratio exceeds `vm.dirty_background_ratio` (async writeback starts)
- Page is older than `vm.dirty_expire_centisecs`

```bash
# Check writeback parameters
docker run --rm --privileged ubuntu:24.04 \
  sysctl vm.dirty_ratio vm.dirty_background_ratio vm.dirty_expire_centisecs

# See current dirty page counts
docker run --rm --privileged ubuntu:24.04 \
  grep -E 'Dirty|Writeback' /proc/meminfo
```

```
Dirty:             24576 kB
Writeback:          4096 kB
WritebackTmp:          0 kB
```

---

## Memory Reclaim: Watermarks and kswapd

The kernel maintains per-NUMA-zone watermarks. Allocation pressure triggers reclaim.

```text
Zone Free Pages
      |
      | WMARK_HIGH  <-- Normal state; no reclaim needed
      |
      | WMARK_LOW   <-- kswapd wakes up; async reclaim begins
      |               (kswapd reclaims until WMARK_HIGH is reached)
      |
      | WMARK_MIN   <-- Direct reclaim: allocating thread itself reclaims
      |               (application latency spike visible here)
      |
      0             <-- OOM killer invoked if reclaim fails

Reclaim targets (in order of preference):
  1. Anonymous + file pages with low Accessed bit (LRU inactive list)
  2. File-backed clean pages (just drop; no I/O needed)
  3. File-backed dirty pages (write to disk, then drop)
  4. Swap-out anonymous pages (write to swap, free page)
  5. OOM kill
```

```bash
# See per-zone watermarks
docker run --rm --privileged ubuntu:24.04 \
  cat /proc/zoneinfo | grep -A 8 'Node 0, zone.*Normal'
```

```
Node 0, zone   Normal
  pages free     45231
        min      3456
        low       4320
        high      5184
```

`vm.watermark_scale_factor` (default 10, range 1-3000) scales watermarks relative to zone size. Increasing it gives kswapd more headroom to reclaim before direct reclaim kicks in — useful for latency-sensitive workloads.

---

## Transparent Huge Pages (THP)

THP lets the kernel automatically use 2 MB PMD-level pages for anonymous memory. The kernel watches for 2 MB aligned anonymous regions and opportunistically promotes them.

```bash
# Control THP (always/madvise/never)
cat /sys/kernel/mm/transparent_hugepage/enabled
# [always] madvise never

# khugepaged scan rate
cat /sys/kernel/mm/transparent_hugepage/khugepaged/scan_sleep_millisecs
```

The container gotcha: a container with 512 KB RSS that grows by 1 byte can trigger a 2 MB alloc if THP is `always`. The kernel allocates a 2 MB physically contiguous range (may require compaction/defrag, which stalls), backs the new page with 2 MB, and reports `AnonHugePages` jump. This manifests as:

- Unexpected RSS spikes in container memory metrics
- Latency spikes in memory-allocating code paths during compaction
- OOM kills that appear to have no causal growth in application logic

For containers: use `madvise` mode + call `madvise(MADV_HUGEPAGE)` only on explicitly huge buffers (JVM heap, DPDK memory pools).

---

## OOM Scoring and Kubernetes QoS

When OOM is invoked, the kernel scores processes to find the kill victim.

```bash
# Read OOM score of a process
cat /proc/$(pgrep -f myapp)/oom_score
cat /proc/$(pgrep -f myapp)/oom_score_adj
```

The score formula approximates:

```
oom_score = (RSS_pages * 1000 / total_pages) + oom_score_adj
```

`oom_score_adj` range: -1000 (never kill) to 1000 (kill first). The kubelet sets these:

| QoS Class   | oom_score_adj | Meaning                                 |
|-------------|---------------|-----------------------------------------|
| Guaranteed  | -997          | Almost never killed; resources = limits |
| Burstable   | 2 - 1000      | Scaled by (request/limit) ratio         |
| BestEffort  | 1000          | Killed first                            |

```bash
# On a kind node, verify kubelet OOM scoring
docker exec kind-control-plane \
  cat /proc/$(docker exec kind-control-plane pgrep kubelet)/oom_score_adj
# -999
```

---

## Reading /proc/meminfo

```bash
docker run --rm --privileged ubuntu:24.04 cat /proc/meminfo
```

```
MemTotal:        8192000 kB   # Physical RAM (excludes firmware/holes)
MemFree:          512000 kB   # Completely unused pages
MemAvailable:    4096000 kB   # MemFree + reclaimable cache (what 'free' shows)
Buffers:          128000 kB   # Page cache for block devices (raw I/O metadata)
Cached:          3072000 kB   # Page cache for files
SwapCached:        16000 kB   # Swap that was read back but swap entry kept
Active:          2560000 kB   # Recently used pages (less likely to reclaim)
Inactive:        1536000 kB   # LRU candidates
AnonPages:       1024000 kB   # Anonymous (heap/stack) pages not in swap
Mapped:           512000 kB   # Pages mapped into at least one process VMA
Shmem:             64000 kB   # tmpfs + SysV shm (counted in Cached)
Slab:             256000 kB   # Kernel slab allocator (dentries, inodes, etc.)
  SReclaimable:   192000 kB   # Slab pages that can be reclaimed under pressure
  SUnreclaim:      64000 kB   # Slab pages that cannot be reclaimed
SwapTotal:       2097152 kB   # Swap space
SwapFree:        2080000 kB   # Available swap
```

`MemAvailable` is the correct field for "can I start this process?" — not `MemFree`. The kernel estimates it by summing `MemFree` + reclaimable `Cached` + `SReclaimable` minus a low-watermark reserve.

---

## Reading /proc/\<pid\>/smaps

`smaps` breaks down each VMA's memory accounting. For a production process:

```bash
docker run --rm ubuntu:24.04 bash -c \
  'cat /proc/self/smaps | head -40'
```

```
7f3a00000000-7f3a00100000 rw-p 00000000 00:00 0  [heap]
Size:               1024 kB   # VMA virtual size
Rss:                 512 kB   # Resident (backed by physical pages)
Pss:                 256 kB   # Proportional: Rss / num_sharers (fair share)
Shared_Clean:          0 kB   # Shared + not modified (page cache, CoW original)
Shared_Dirty:          0 kB   # Shared + modified
Private_Clean:         0 kB   # Private + not modified (read-only mapped file)
Private_Dirty:       512 kB   # Private + modified (heap, stack writes)
Referenced:          512 kB   # Marked referenced since last clear
Anonymous:           512 kB   # Not file-backed
LazyFree:              0 kB   # Marked MADV_FREE, not yet reclaimed
AnonHugePages:         0 kB   # THP-backed anonymous pages
ShmemPmmapped:         0 kB
FilePmdMapped:         0 kB
Shared_Hugetlb:        0 kB
Private_Hugetlb:       0 kB
Swap:                  0 kB   # Pages currently in swap
SwapPss:               0 kB
Locked:                0 kB   # mlock()ed pages
```

PSS (Proportional Set Size) is the correct metric for per-container memory attribution. If a page is shared by 4 processes, each is charged PSS = page_size / 4. RSS double-counts shared pages; WSS (Working Set Size) needs `Referenced` clear + re-measure cycle.

---

## Cgroup Memory Accounting

cgroup v2 tracks memory at the cgroup level. Kubernetes uses it to enforce pod resource limits.

```bash
# From inside a kind node
docker exec kind-control-plane bash -c \
  'cat /sys/fs/cgroup/kubepods/memory.stat | head -20'
```

```
anon 102400000
file 51200000
kernel_stack 1048576
pagetables 524288
percpu 32768
sock 0
shmem 2097152
file_mapped 10485760
file_dirty 1048576
file_writeback 0
```

`memory.current` = all memory charged to cgroup (anon + file + kernel).
`memory.high` = soft limit; triggers reclaim but doesn't OOM.
`memory.max` = hard limit; triggers OOM kill within cgroup.

The gotcha: page cache is counted. A pod reading logs (file I/O) can be OOM-killed because page cache fills `memory.max`. Add `memory.swap.max = 0` to prevent swap usage, and set `memory.high` below `memory.max` to give the kernel breathing room before the hard limit.

---

## Debugging

### Scenario 1: Pod OOM-killed but application logs show no growth

```bash
# Check OOM kill reason in dmesg
docker exec kind-control-plane dmesg | grep -i 'oom\|killed'
# [12345.678] oom-kill:constraint=CONSTRAINT_MEMCG,nodemask=(null),
#   cpuset=pod_cgroup,mems_allowed=0,oom_memcg=/kubepods/burstable/pod123,
#   task_memcg=/kubepods/burstable/pod123/container456,task=myapp,pid=1234,uid=0

# Check what's actually in the cgroup memory
docker exec kind-control-plane \
  cat /sys/fs/cgroup/kubepods/burstable/pod123/memory.stat | grep -E 'file|anon'
```

If `file` is large, the pod is being killed for page cache accumulated by its own reads. Solution: either increase memory limit or mount a tmpfs for the high-IO path to bypass page cache attribution.

### Scenario 2: Process RSS growing but no obvious leak

```bash
# Summarize smaps by VMA type
docker run --rm ubuntu:24.04 bash -c \
  'awk "/^[0-9a-f]/{vma=\$NF} /^Rss/{print vma, \$2}" /proc/self/smaps | sort -k2 -rn | head -20'

# Check for anonymous vs file-backed growth
docker run --rm ubuntu:24.04 bash -c \
  'grep -E "^(Anonymous|Rss)" /proc/self/smaps | paste - - | awk "{rss+=\$2; anon+=\$4} END {print \"Rss:\", rss, \"Anon:\", anon}"'
```

### Scenario 3: High page fault rate causing CPU overhead

```bash
# Count page faults per process
docker run --rm ubuntu:24.04 bash -c \
  'cat /proc/self/stat | awk "{print \"minor:\", \$10, \"major:\", \$12}"'

# System-wide fault rate
docker run --rm --privileged ubuntu:24.04 \
  awk '/pgfault/{print "minor:", $2} /pgmajfault/{print "major:", $2}' /proc/vmstat
```

Major faults (page not in RAM, must read from disk/swap) are expensive (~10ms). Minor faults (page in cache, just map it) are cheap (~1 microsecond). High major faults = working set exceeds RAM.

### Scenario 4: THP causing latency spikes

```bash
# Detect THP compaction activity
docker run --rm --privileged ubuntu:24.04 \
  grep -E 'compact|thp' /proc/vmstat | grep -v '^\(.*\) 0$'

# Watch khugepaged activity in real time
docker run --rm --privileged ubuntu:24.04 bash -c \
  'while true; do grep thp_fault_alloc /proc/vmstat; sleep 1; done'
```

---

## Checkpoint

**Q1: `MemAvailable` is 4 GB but a process allocation fails with ENOMEM. What's the most likely cause?**

A: `MemAvailable` doesn't account for fragmentation. The kernel may need contiguous physical pages (for huge page allocations, DMA buffers, or slab objects requiring physically contiguous memory). `MemAvailable` can show free memory that is fragmented into non-contiguous regions. Check `/proc/buddyinfo` for fragmentation by order: `order 10` = 4 MB contiguous blocks; zero in high orders confirms fragmentation is the cause.

**Q2: A container is OOM-killed at 450 MB RSS, but its `memory.max` is 512 MB. No memory leak is apparent. What do you check first?**

A: Check `memory.stat` for `file` accounting. The 512 MB limit counts page cache attributed to the container. If the app does heavy file reads, page cache fills up the cgroup budget even though the app's heap is small. Confirm with `cat /sys/fs/cgroup/.../memory.stat | grep file`. Fix: increase limit, use `MADV_SEQUENTIAL + drop_caches`, or set `memory.high` to trigger reclaim earlier.

**Q3: Explain the difference between RSS and PSS and why PSS is correct for memory attribution in multi-process containers.**

A: RSS (Resident Set Size) counts every resident page for the process, including shared pages counted once per process. If 4 processes share a 100 MB shared library, each has 100 MB RSS, but the library consumes only 100 MB total. PSS (Proportional Set Size) charges each process `shared_page_size / num_sharers`. The 4-process example gives each 25 MB PSS, summing to 100 MB total — accurate. In containers with multiple processes (init + app + sidecar), PSS correctly attributes memory to the container boundary.

**Q4: What does `oom_score_adj = -997` mean, and what breaks if you set it to -1000 for a critical pod?**

A: `-997` means the pod is very unlikely to be OOM-killed (Guaranteed QoS in Kubernetes). Score formula means it needs to have an extremely large RSS relative to system RAM before its score exceeds other processes. `-1000` means never killed (OOM killer will skip it entirely). The risk: if that pod is the memory leak source, the OOM killer will kill innocent victims (other pods, system daemons) while the leaking pod continues growing, eventually causing node instability. Kubernetes intentionally uses `-997` not `-1000` to allow OOM kill as a last resort.

**Q5: Walk through what happens when `vm.dirty_ratio` is hit during a write-heavy batch job in a container.**

A: When dirty pages exceed `vm.dirty_ratio` (percentage of total RAM), the kernel blocks the writing process in `balance_dirty_pages()` until writeback catches up. The writing thread stalls — this is the latency spike. The fix is not to increase `dirty_ratio` but to either: (1) reduce IO concurrency so dirty accumulation stays under `dirty_background_ratio` where async writeback handles it without stalling, or (2) use `O_DIRECT` to bypass page cache for sequential writes where re-read is unlikely.
