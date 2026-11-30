# cgroups v2: Resource Control From First Principles

In 2021, a production Kubernetes cluster at a major bank had a memory leak in a Java service that grew to 4GB. The OOM killer triggered and killed a sidecar envoy proxy instead of the leaking Java container — because the envoy had touched fewer pages recently and had a lower `oom_score_adj`. All traffic to that pod dropped until the sidecar restarted. The Java process survived. The engineers had not set `limits.memory` on the Java container, so the OOM killer was operating on the entire pod's memory footprint without the K8s-intended hierarchy. This module explains how to design cgroup hierarchies that make the OOM killer do what you intend.

---

## cgroup v1 vs v2: Why v2 Exists

cgroup v1 had a fundamental design flaw: each controller (cpu, memory, blkio) had its own independent hierarchy. A process could be in `cpu:/prod/web` and `memory:/staging/batch` simultaneously — incoherent hierarchies that made it impossible to reason about which slice a process belonged to.

```text
  cgroup v1 (broken hierarchy):
  
  /sys/fs/cgroup/cpu/           /sys/fs/cgroup/memory/
        prod/                         staging/
          web/                          batch/
            (nginx PID 1234)               (nginx PID 1234)
  
  nginx is in "prod/web" for CPU but "staging/batch" for memory.
  Applying limits consistently is impossible.

  cgroup v2 (unified hierarchy):
  
  /sys/fs/cgroup/
        kubepods/
          guaranteed/
            pod-abc123/
              container-def456/   ← nginx PID 1234 is HERE in ALL controllers
                cpu.weight
                cpu.max
                memory.max
                memory.high
                io.max
                pids.max
```

v2 unified hierarchy: a process is in exactly one cgroup, and all controllers apply to that one cgroup. This is the only way K8s can enforce coherent QoS guarantees.

---

## The Hierarchy: Real File Paths in Kubernetes

```text
  /sys/fs/cgroup/                    (root cgroup)
  ├── cgroup.controllers             = "cpuset cpu io memory hugetlb pids rdma"
  ├── cgroup.subtree_control         = "+cpu +memory +io +pids"
  ├── kubepods/
  │   ├── cgroup.subtree_control     = "+cpu +memory +io +pids"
  │   ├── guaranteed/                (BestEffort/Burstable/Guaranteed QoS classes)
  │   │   └── pod-<uid>/             (one dir per pod, uid from K8s pod spec)
  │   │       ├── cgroup.procs       (PIDs in this pod's pause container)
  │   │       ├── container-<id>/    (one dir per container in pod)
  │   │       │   ├── cgroup.procs   (PIDs of this container's processes)
  │   │       │   ├── cpu.weight     (proportional CPU share)
  │   │       │   ├── cpu.max        (hard quota: "quota period" in µs)
  │   │       │   ├── cpu.stat       (throttle stats)
  │   │       │   ├── memory.max     (hard memory limit → OOM killer)
  │   │       │   ├── memory.high    (soft limit → reclaim trigger)
  │   │       │   ├── memory.current (current usage)
  │   │       │   ├── memory.stat    (detailed breakdown)
  │   │       │   ├── io.max         (bandwidth/IOPS limits per device)
  │   │       │   └── pids.max       (max PIDs in this cgroup)
  │   │       └── container-<id2>/
  │   └── burstable/
  │       └── pod-<uid2>/
  │           └── container-<id3>/
  └── system.slice/                  (systemd services, kubelet itself)
      └── kubelet.service/
```

```bash
# Find the cgroup path of a running container on a node:
docker run --rm --privileged ubuntu:24.04 bash -c '
  sleep 100 &
  PID=$!
  
  # Method 1: read /proc/<pid>/cgroup
  cat /proc/$PID/cgroup
  # Output (cgroup v2): 0::/user.slice/user-1000.slice/session-1.scope

  # Method 2: find cgroup.procs containing this PID
  grep -rl $PID /sys/fs/cgroup/*/cgroup.procs 2>/dev/null | head -3
  
  kill $PID
'
```

---

## cgroup.controllers and cgroup.subtree_control

Before a controller (cpu, memory, io) can be used in a cgroup, it must be enabled in the parent's `cgroup.subtree_control`. This is the propagation mechanism:

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Show available controllers:
  cat /sys/fs/cgroup/cgroup.controllers
  # Output: cpuset cpu io memory hugetlb pids rdma
  
  # Show which controllers are delegated to children:
  cat /sys/fs/cgroup/cgroup.subtree_control
  # Output: cpu io memory pids (what is delegated down)
  
  # Create a test hierarchy:
  mkdir -p /sys/fs/cgroup/test/inner
  
  # Enable cpu and memory for children of /test:
  echo "+cpu +memory" > /sys/fs/cgroup/test/cgroup.subtree_control
  
  # Now inner/ can use cpu and memory controllers:
  cat /sys/fs/cgroup/test/inner/cgroup.controllers
  # Output: cpu memory

  # NOTE: a cgroup can EITHER have processes (leaf) OR enable subtree_control
  # for children — not both (the "no internal processes" rule in v2)
  # K8s puts container PIDs in leaf cgroups (container-<id>/), not in pod-<uid>/
'
```

---

## cpu.max: Hard Throttle

```text
  cpu.max format: "<quota> <period>"
  Both values in microseconds.
  
  "max 100000"    = no limit (default, "max" = unlimited)
  "100000 100000" = 100% of one CPU (100ms of runtime per 100ms period)
   "50000 100000" = 50% of one CPU (50ms per 100ms) → K8s limits.cpu: 500m
   "25000 100000" = 25% of one CPU → K8s limits.cpu: 250m
   "200000 100000" = 200% = 2 full CPUs (burst across cores)
   
  How throttle works:
    CFS bandwidth controller tracks consumption per period.
    At period start: cgroup gets "quota" tokens (in µs of CPU).
    Each task running in cgroup drains tokens.
    Tokens exhausted → all tasks moved out of runqueue until next period.
    
  Period boundary (100ms by default) = maximum throttle recovery time.
  A CPU spike at t=0ms that uses all 50ms quota by t=50ms:
    → throttled from t=50ms to t=100ms (50ms of stall)
    → next period: tokens refill, tasks resume
```

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  mkdir -p /sys/fs/cgroup/throttle_test
  echo "+cpu" > /sys/fs/cgroup/cgroup.subtree_control
  
  # Limit to 50% CPU:
  echo "50000 100000" > /sys/fs/cgroup/throttle_test/cpu.max
  
  # Add current shell to cgroup:
  echo $$ > /sys/fs/cgroup/throttle_test/cgroup.procs
  
  # Run CPU-intensive task and observe throttling:
  timeout 3 bash -c "while true; do :; done" &
  sleep 2
  
  # Check throttle stats:
  cat /sys/fs/cgroup/throttle_test/cpu.stat
  # Key fields:
  # nr_throttled 42       ← number of throttle events
  # throttled_usec 1250000 ← 1.25 seconds of throttle time
  # nr_bursts 0           ← bursts into spare CPU (requires cpu.max with period)
'
```

---

## memory.max vs memory.high: OOM Hierarchy

```text
  Memory limit model (cgroup v2):
  
  memory.high ────── soft limit (default: "max", disabled)
      │               When exceeded: kernel marks cgroup for reclaim
      │               Future allocations trigger synchronous reclaim
      │               Process does NOT die — it just slows down
      │               K8s sets this based on memory.requests (not limits)
      │
      ▼
  memory.max ─────── hard limit
      │               When exceeded: OOM killer runs WITHIN the cgroup
      │               Kills the process with highest oom_score in cgroup
      │               K8s sets this from limits.memory
      │
      ▼
  memory.swap.max ── swap limit (default: 0, swap disabled in K8s)
  
  Typical K8s configuration for a Java pod:
    requests.memory: 512Mi  → memory.high = 512Mi (optional, kubelet-configurable)
    limits.memory:   1Gi    → memory.max  = 1Gi
    
  OOM killer decision within cgroup:
    1. Finds all tasks in cgroup and descendants
    2. Scores each: oom_score = (rss / total_memory) * 1000
    3. Adjusts by oom_score_adj (-1000 to +1000, set by K8s via oomScoreAdj)
    4. Kills highest scorer
    
  K8s oom_score_adj by QoS:
    Guaranteed pods:  oom_score_adj = -997 (nearly immune)
    Burstable pods:   oom_score_adj = 2 + 1000*(requests/limits)  (proportional)
    BestEffort pods:  oom_score_adj = 1000  (killed first)
```

```bash
# Observe memory.stat in real time:
docker run --rm --privileged ubuntu:24.04 bash -c '
  mkdir -p /sys/fs/cgroup/mem_test
  echo "+memory" > /sys/fs/cgroup/cgroup.subtree_control
  echo "100M" > /sys/fs/cgroup/mem_test/memory.max
  echo $$ > /sys/fs/cgroup/mem_test/cgroup.procs
  
  # Allocate memory and watch:
  python3 -c "
import time
data = []
for i in range(10):
    data.append(b'\x00' * (10 * 1024 * 1024))  # 10MB each
    print(f\"Allocated {(i+1)*10}MB\")
    time.sleep(0.5)
" &
  
  for i in $(seq 1 15); do
    sleep 0.5
    echo -n "current: "
    cat /sys/fs/cgroup/mem_test/memory.current
  done
'
```

---

## PSI: Pressure Stall Information

PSI measures resource saturation as a percentage of time tasks were stalled waiting for CPU, memory, or I/O. This is more actionable than utilization — 95% CPU utilization tells you nothing about whether tasks were actually delayed; PSI directly quantifies that delay.

```text
  PSI stall categories:
  
  "some" = at least ONE task was stalled during the measurement window
           (resource is a bottleneck for someone)
  "full" = ALL runnable tasks were stalled (complete resource starvation)
           (nothing could make progress)
  
  Time windows: 10s, 60s, 300s (like load average)
  Value: percentage of that window spent stalled
  
  PSI Stall Diagram:

  Time ──────────────────────────────────────────────────────────►
       0    1    2    3    4    5    6    7    8    9    10 seconds

  Task A: [running][stalled]  [running][stalled][running][running]
  Task B: [running][running][stalled] [running][running][running ]

  "some" cpu stall: 1s + 1s = 2 seconds stalled for at least one task
  → some/avg10 = 20%
  
  "full" cpu stall: only second 2–3 (both stalled simultaneously)
  → full/avg10 = 10%

  PSI files:
    /sys/fs/cgroup/<cgroup>/cpu.pressure
    /sys/fs/cgroup/<cgroup>/memory.pressure
    /sys/fs/cgroup/<cgroup>/io.pressure
```

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Read system-wide PSI:
  cat /proc/pressure/cpu
  # Output:
  # some avg10=0.00 avg60=0.00 avg300=0.00 total=12345
  # full avg10=0.00 avg60=0.00 avg300=0.00 total=5678
  
  cat /proc/pressure/memory
  cat /proc/pressure/io
  
  # PSI thresholds for alerting (Grafana/Prometheus):
  # cpu.pressure some/avg10 > 20% → CPU saturation
  # memory.pressure full/avg10 > 1% → severe memory pressure (usually before OOM)
  # io.pressure some/avg10 > 50% → I/O bottleneck
'
```

---

## io.max: Block I/O Throttling

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # List block devices (need major:minor):
  ls -la /dev/sda 2>/dev/null || ls -la /dev/vda 2>/dev/null || lsblk
  
  mkdir -p /sys/fs/cgroup/io_test
  echo "+io" > /sys/fs/cgroup/cgroup.subtree_control
  
  # Format: "major:minor rbps=N wbps=N riops=N wiops=N"
  # Limit write to 10MB/s and 1000 IOPS on /dev/sda (8:0):
  echo "8:0 wbps=10485760 wiops=1000" > /sys/fs/cgroup/io_test/io.max
  
  cat /sys/fs/cgroup/io_test/io.max
  # Output: 8:0 rbps=max wbps=10485760 riops=max wiops=1000
  
  # Read io.stat for accounting:
  cat /sys/fs/cgroup/io_test/io.stat
  # 8:0 rbytes=0 wbytes=102400 rios=0 wios=5 dbytes=0 dios=0
'
```

---

## pids.max: Fork Bomb Prevention

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  mkdir -p /sys/fs/cgroup/pid_test
  echo "+pids" > /sys/fs/cgroup/cgroup.subtree_control
  
  # Limit to 10 PIDs:
  echo 10 > /sys/fs/cgroup/pid_test/pids.max
  echo $$ > /sys/fs/cgroup/pid_test/cgroup.procs
  
  # Try fork bomb: will fail at pids.max with EAGAIN from fork():
  for i in $(seq 1 15); do sleep 1 & done 2>&1
  # Output: bash: fork: retry: Resource temporarily unavailable
  
  cat /sys/fs/cgroup/pid_test/pids.current  # shows current count
  cat /sys/fs/cgroup/pid_test/pids.events   # shows "max" hit count
'
```

---

## K8s Requests/Limits → cgroup File Mapping

```text
  Kubernetes Pod spec              cgroup v1 file           cgroup v2 file
  ──────────────────────────────────────────────────────────────────────────
  requests.cpu: 500m          cpu.shares = 512          cpu.weight = 50
                              (formula: 1024 * 500/1000) (formula: 1 + (10000-1)*500/1000000
                                                           ≈ 6, actually kubelet uses different
                                                           formula: weight = milliCPU * 1024/1000)
  
  limits.cpu: 1               cpu.cfs_quota_us = 100000  cpu.max = "100000 100000"
                              cpu.cfs_period_us = 100000
  
  limits.cpu: 500m            cpu.cfs_quota_us = 50000   cpu.max = "50000 100000"
  
  requests.memory: 256Mi      (no v1 file — soft hint only) memory.high = 268435456 (optional)
  
  limits.memory: 512Mi        memory.limit_in_bytes =    memory.max = 536870912
                              536870912
  
  limits.memory: 512Mi        memory.memsw.limit_in_bytes memory.swap.max = 0 (K8s default)
  (swap disabled)             = 536870912
  
  no limits.cpu               cpu.cfs_quota_us = -1      cpu.max = "max 100000"
  (unbounded)
```

```bash
# Verify on a running K8s pod (via node shell):
# kubectl debug node/<nodename> -it --image=ubuntu:24.04
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Simulate: find cgroup path from PID:
  PID=1  # replace with real container PID
  CGROUP=$(cat /proc/$PID/cgroup | grep -v "^$" | head -1 | cut -d: -f3)
  CGROUP_PATH="/sys/fs/cgroup${CGROUP}"
  
  echo "=== CPU ==="
  cat ${CGROUP_PATH}/cpu.max 2>/dev/null || echo "not set"
  cat ${CGROUP_PATH}/cpu.weight 2>/dev/null || echo "not set"
  
  echo "=== Memory ==="
  cat ${CGROUP_PATH}/memory.max 2>/dev/null || echo "not set"
  cat ${CGROUP_PATH}/memory.current 2>/dev/null || echo "not set"
  
  echo "=== Throttle stats ==="
  cat ${CGROUP_PATH}/cpu.stat 2>/dev/null | grep -E "throttled|nr_"
'
```

---

## /proc/cgroups: Legacy Overview

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  cat /proc/cgroups
'
# Output (on cgroup v2 system, v1 controllers disabled):
# #subsys_name  hierarchy  num_cgroups  enabled
# cpuset        0          1            1
# cpu           0          1            1
# cpuacct       0          1            1
# blkio         0          1            1
# memory        0          1            1
# devices       0          1            1
# freezer       0          1            1
# net_cls       0          1            1
# perf_event    0          1            1
# net_prio      0          1            1
# hugetlb       0          1            1
# pids          0          1            1
# rdma          0          1            1
# misc          0          1            1
#
# hierarchy=0 means unified v2 (all controllers in single hierarchy)
# On a v1 system, each controller has its own hierarchy number
```

---

## Debugging

### Scenario 1: Java pod OOM-killed despite having memory available

```bash
# The OOM killer killed the wrong process — OOM score misconfiguration
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Check oom_score and oom_score_adj for processes:
  for pid in $(ls /proc | grep "^[0-9]"); do
    score=$(cat /proc/$pid/oom_score 2>/dev/null) || continue
    adj=$(cat /proc/$pid/oom_score_adj 2>/dev/null) || continue
    comm=$(cat /proc/$pid/comm 2>/dev/null) || continue
    echo "$score $adj $comm"
  done | sort -rn | head -10
  # Highest oom_score = most likely to be killed
  # K8s should set oom_score_adj = -997 for Guaranteed pods
  # If your Java pod shows oom_score_adj = 2 it was classified as Burstable
  # → check that requests == limits in pod spec
'
```

### Scenario 2: Container using more memory than memory.max should allow

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # memory.max exceeded but no OOM? Check memory.swap.max:
  PID=<container_pid>
  CGROUP=$(cat /proc/$PID/cgroup | head -1 | cut -d: -f3)
  
  cat /sys/fs/cgroup${CGROUP}/memory.max
  cat /sys/fs/cgroup${CGROUP}/memory.swap.max
  cat /sys/fs/cgroup${CGROUP}/memory.current
  # If memory.current > memory.max but swap.max is nonzero:
  # container is using swap beyond the memory limit
  # K8s nodes should disable swap entirely for predictable behavior
'
```

### Scenario 3: Diagnosing CPU throttling with PSI

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Monitor CPU pressure in real time:
  watch -n 1 "
    echo === System CPU PSI ===
    cat /proc/pressure/cpu
    echo
    echo === Memory PSI ===
    cat /proc/pressure/memory
  "
  
  # For a specific K8s cgroup:
  CGROUP_PATH="/sys/fs/cgroup/kubepods/burstable/pod<uid>/container<id>"
  watch -n 1 "cat ${CGROUP_PATH}/cpu.pressure; cat ${CGROUP_PATH}/memory.pressure"
'
```

### Scenario 4: Finding which cgroup a process belongs to

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # For cgroup v2: single entry
  PID=1234
  cat /proc/$PID/cgroup
  # Output: 0::/kubepods/burstable/pod-abc/container-def
  
  # Navigate to cgroup:
  CGROUP=$(cat /proc/$PID/cgroup | cut -d: -f3)
  ls /sys/fs/cgroup${CGROUP}/
  
  # Find memory stats for this container:
  cat /sys/fs/cgroup${CGROUP}/memory.stat | grep -E "^(anon|file|slab|sock|cache)"
  # anon: anonymous memory (heap, stack) — not reclaimable without OOM
  # file: page cache (reclaimable)
  # Mostly anon + growing → memory leak; mostly file → cache (not a leak)
'
```

---

## Checkpoint

**Q1: A pod with `requests.memory: 256Mi` and `limits.memory: 512Mi` is using 480Mi. The node has 1Gi free. The pod OOM-kills. Why?**

The OOM killer is cgroup-scoped. When the container's memory usage exceeds `memory.max` (which corresponds to `limits.memory = 512Mi`), the kernel runs the OOM killer within that cgroup regardless of system-wide free memory. The node having free memory is irrelevant — the cgroup limit is a hard cap. The OOM killer kills the highest-scoring process within the cgroup (or the cgroup entirely if `memory.oom.group` is set). To prevent this: either raise `limits.memory`, fix the memory leak, or if the usage is expected (JVM heap), set `limits.memory` appropriately to cover JVM's configured max heap plus overhead.

**Q2: What is the difference between `memory.high` and `memory.max`, and which one does K8s use for `limits.memory`?**

`memory.high` is a soft threshold: when exceeded, the kernel aggressively reclaims page cache and other reclaimable memory from the cgroup, and future allocations are slowed by reclaim pressure, but processes are not killed. `memory.max` is a hard threshold: when exceeded, the OOM killer runs and kills processes within the cgroup. K8s sets `limits.memory` to `memory.max`. `memory.high` is not used by K8s by default (it appears as "max" = unlimited), though the cgroup-aware OOM handling in newer K8s versions can optionally set it.

**Q3: A pod has `limits.cpu: 2` on a 4-CPU node. The pod is compute-intensive and all 4 CPUs are otherwise idle. Will the pod be throttled?**

Yes. `limits.cpu: 2` is enforced via `cpu.max = "200000 100000"` — the cgroup gets 200ms of CPU time per 100ms period. Even if other CPUs are idle, the CFS bandwidth controller counts only the quota assigned to this cgroup. After consuming 200ms of CPU time in a 100ms window, the pod is throttled for the remainder of that period regardless of system load. CPU requests (`requests.cpu`) control proportional shares (what you get when CPUs are contested), while limits enforce a hard cap that applies even when CPUs are idle.

**Q4: Explain the "no internal processes" rule in cgroup v2 and why K8s's cgroup hierarchy has an extra leaf level.**

In cgroup v2, a non-leaf cgroup (one that has child cgroups) cannot have processes assigned directly to it — only leaf cgroups can contain processes. This is enforced: writing a PID to `cgroup.procs` in a cgroup that has `cgroup.subtree_control` enabled fails with `EBUSY`. K8s uses `pod-<uid>/` as an intermediate cgroup to set pod-level limits (the pause container's cgroup), and `pod-<uid>/container-<id>/` as leaf cgroups for each container's processes. This two-level structure allows pod-level memory accounting while keeping container processes in proper leaf nodes.

**Q5: A node shows high PSI `memory.full/avg10 = 15%`. What does this mean and what should you investigate first?**

`memory.full/avg10 = 15%` means that for 15% of the last 10 seconds, ALL runnable tasks on the node were stalled waiting for memory — no progress was being made anywhere. This is a critical saturation signal, far beyond normal pressure. The immediate investigation path: check `vmstat 1` for nonzero `si`/`so` (swap in/out); check `cat /proc/meminfo` for `MemAvailable` near zero; find the cgroup with highest `memory.current` relative to `memory.max` using `find /sys/fs/cgroup -name memory.current -exec sh -c 'echo "$1: $(cat $1)"' _ {} \; | sort -t: -k2 -rn | head -10`. The likely culprit is a pod without memory limits consuming the node's available memory and triggering kernel reclaim that is starving all other cgroups.
