# Processes, Threads, and Scheduling: How the Kernel Shares the CPU

In 2019, a Kubernetes node at a large fintech ran 180 pods with a mix of CPU-intensive batch jobs and latency-sensitive API servers. The API server p99 latency was 400ms despite the nodes being at 60% CPU utilization. The root cause: the batch pods were in the same CFS runqueue, their cumulative weight was 90% of total weight, and the API server pods were starved for CPU time for up to 300ms between getting slices. The fix was not "add more nodes" — it was `cpu.weight` on the right cgroup hierarchy. This module explains why that worked.

---

## task_struct: The Kernel's Process Representation

Every schedulable entity in Linux — process or thread — is a `struct task_struct`. It is large (~9KB on x86-64 with CONFIG_SCHED_DEBUG). Key fields:

```text
struct task_struct (simplified, kernel/include/linux/sched.h)
─────────────────────────────────────────────────────────────
  volatile long      state;         // TASK_RUNNING, TASK_INTERRUPTIBLE, etc.
  void              *stack;         // kernel stack pointer
  struct mm_struct  *mm;            // virtual memory descriptor (NULL for kthreads)
  struct mm_struct  *active_mm;     // mm used when mm==NULL (borrowed from prev task)
  pid_t              pid;           // thread ID (what getpid() returns is tgid)
  pid_t              tgid;          // thread group ID = process ID
  struct task_struct *group_leader; // main thread of thread group
  struct list_head   thread_group;  // list of all threads in this process
  struct sched_entity se;           // CFS scheduler entity (vruntime lives here)
  struct sched_rt_entity rt;        // RT scheduler entity
  struct sched_dl_entity dl;        // deadline scheduler entity
  int                prio;          // dynamic priority (100..139 for normal tasks)
  int                static_prio;   // set by nice(), maps to prio
  unsigned int       policy;        // SCHED_NORMAL, SCHED_FIFO, SCHED_RR, SCHED_DEADLINE
  int                exit_code;     // exit status
  struct files_struct *files;       // open file descriptor table
  struct fs_struct   *fs;           // cwd, root
  struct signal_struct *signal;     // signals, timers (shared among threads)
  struct sighand_struct *sighand;   // signal handlers
  struct nsproxy    *nsproxy;       // namespace pointers (net, pid, mnt, ...)
  struct css_set    *cgroups;       // cgroup membership
```

**fork vs thread distinction**: When `fork()` is called, the kernel calls `copy_process()` which allocates a new `task_struct` and a new `mm_struct` (copy-on-write). When `pthread_create()` is called, `clone(CLONE_VM | CLONE_FS | CLONE_FILES | CLONE_SIGHAND | CLONE_THREAD, ...)` is invoked. The critical flag is `CLONE_VM` — both `task_struct`s point to the **same** `mm_struct`. Both have different `pid` values but the same `tgid`.

```text
  FORK (copy_process without CLONE_VM)       CLONE (pthreads, CLONE_VM set)
  ─────────────────────────────────          ─────────────────────────────
  parent task_struct ──► mm_struct A         parent task_struct ──► mm_struct A
                                                                          ▲
  child  task_struct ──► mm_struct B         child  task_struct ──────────┘
                         (COW copy)          (same mm_struct, different pid/stack)

  B shares page tables with A via COW.       Both see identical virtual addresses.
  Write → page fault → private copy.         No fault needed: same physical pages.
```

---

## Process State Machine

```text
                    fork()/clone()
                         │
                         ▼
                  ┌─────────────┐
              ┌──►  TASK_RUNNING │◄──────────────────────────┐
              │   └─────────────┘   scheduler picks task      │
              │          │                                     │
              │   scheduled out                        I/O completes /
              │   (time slice)                         signal arrives /
              │          │                             wait_queue wakeup
              │          ▼
              │   ┌──────────────────────────┐
              │   │  TASK_INTERRUPTIBLE (S)  │  waiting for event (can receive signals)
              │   └──────────────────────────┘
              │          │
              │   blocked on slow I/O (disk, NFS, some kernel locks)
              │          │
              │          ▼
              │   ┌────────────────────────────┐
              │   │  TASK_UNINTERRUPTIBLE (D)  │  cannot receive signals, CANNOT be killed
              │   └────────────────────────────┘
              │          │
              │   I/O completes (only exit)
              │          └──────────────────────────────────────► back to TASK_RUNNING
              │
              │   exit() called
              │          │
              │          ▼
              │   ┌────────────────────┐
              │   │  TASK_ZOMBIE (Z)   │  task_struct retained, waiting for parent wait()
              │   └────────────────────┘
              │          │
              │   parent calls wait()
              │          │
              │          ▼
              │   task_struct freed
              │
              │   SIGSTOP received
              └───────── ◄ TASK_STOPPED (T)  (also: ptrace TASK_TRACED)
```

**D state in production**: An NFS mount timing out will put all processes reading that mount into D state. `ps aux | awk '$8=="D"'` lists them. They cannot be killed with `kill -9` — only resolving the I/O (or rebooting) frees them. This is by design: allowing signal delivery during kernel I/O would leave kernel data structures in inconsistent states.

```bash
# Find D-state processes:
docker run --rm --privileged ubuntu:24.04 bash -c '
  ps -eo pid,stat,comm | awk '\''$2~/^D/ {print $0}'\''
  # or:
  cat /proc/*/status 2>/dev/null | awk -F: '\''$1=="State" && $2~/D/ {print FILENAME, $2}'\''
'
```

---

## CFS: vruntime and the Red-Black Tree

CFS (Completely Fair Scheduler) tracks each task's virtual runtime (`vruntime`). The scheduler always picks the task with the smallest vruntime (the "most deserving" of CPU time). The run queue is a red-black tree ordered by vruntime, so min-vruntime lookup is O(log N).

**vruntime update formula:**

```
vruntime += Δt * (NICE_0_LOAD / weight)

where:
  Δt           = actual CPU time consumed (in nanoseconds)
  NICE_0_LOAD  = 1024 (the weight of a nice-0 task)
  weight       = task's weight derived from nice value

Nice → weight table (kernel/sched/core.c sched_prio_to_weight[]):
  nice -20 → weight 88761   (vruntime advances slowly → gets more CPU)
  nice   0 → weight  1024   (baseline)
  nice +19 → weight    15   (vruntime advances fast → gets less CPU)

A nice -20 task vs nice 0 task on same CPU:
  nice -20: vruntime += Δt * (1024/88761) ≈ Δt * 0.0115  (slow)
  nice   0: vruntime += Δt * (1024/1024)  = Δt * 1.0000  (fast)
  Ratio: nice 0 task's vruntime advances ~87x faster → gets ~87x less CPU time.
```

```text
  CFS Run Queue (red-black tree, ordered by vruntime)

                 vruntime
  ◄──────────────────────────────────────────►
  [task A: 1200ms] [task B: 1350ms] [task C: 1700ms] [task D: 2100ms]
        │
        └── next to run (leftmost node = minimum vruntime)

  Task A runs for Δt=4ms:
  A.vruntime += 4,000,000 * (1024/1024) = 4,000,000 ns = 4ms
  A.new_vruntime = 1200 + 4 = 1204ms

  Reinsert A. New leftmost: task B (1350ms). B runs next.
```

**Latency target**: CFS has `sched_latency_ns` (default 6ms on modern kernels with <= 8 tasks; scaled up with more tasks). Every task should get CPU within this window. With 1000 tasks on one CPU, the latency per task can reach seconds — this is the scenario the fintech cluster hit.

---

## EEVDF: Linux 6.6+ Scheduler

EEVDF (Earliest Eligible Virtual Deadline First) replaced CFS in Linux 6.6. The core difference: tasks have both a `vruntime` (lag) and a `virtual deadline`. The scheduler picks the task with the earliest deadline among those that are "eligible" (their lag is non-negative — they haven't consumed more than their fair share).

```text
  EEVDF Timeline (two tasks, equal weight)

  Time ──────────────────────────────────────────────────────►
       0        4        8        12       16       20

  Task A: eligible at t=0, deadline at t=4
  Task B: eligible at t=0, deadline at t=4

  t=0: Both eligible. A has earlier deadline? Pick A. A runs [0,4).
  t=4: A's deadline expired. B eligible, deadline=8. Run B. [4,8).
  t=8: A re-eligible (lag = 0), deadline = 12. Run A. [8,12).
  ...

  If Task B was sleeping and woke late:
  t=0: Only A eligible. A runs continuously until B wakes.
  t=6: B wakes. B's lag is -6ms (it's "behind" its fair share).
       B becomes eligible immediately (negative lag = owed time).
       B's deadline = now + slice = 10ms.
  t=6: B preempts A (B has earlier deadline=10 < A's current deadline).
       B runs. Prevents starvation that CFS could exhibit for late-waking tasks.
```

EEVDF prevents the case where a task waking up after a sleep gets punished for missing its CFS timeslot. This directly benefits latency-sensitive services that spend time sleeping between requests.

---

## cgroup CPU Control

```bash
# In a kind node or privileged container (cgroup v2):
docker run --rm --privileged --cgroupns=host ubuntu:24.04 bash -c '
  # Create a test cgroup:
  mkdir -p /sys/fs/cgroup/test
  echo "+cpu" > /sys/fs/cgroup/cgroup.subtree_control
  echo "+cpu" > /sys/fs/cgroup/test/cgroup.subtree_control 2>/dev/null || true

  # Set weight (default 100, range 1–10000):
  echo 200 > /sys/fs/cgroup/test/cpu.weight
  cat /sys/fs/cgroup/test/cpu.weight
  # → 200

  # Set hard throttle: 50ms quota per 100ms period = 50% one CPU:
  echo "50000 100000" > /sys/fs/cgroup/test/cpu.max
  cat /sys/fs/cgroup/test/cpu.max
  # → 50000 100000

  # Read current throttle stats:
  cat /sys/fs/cgroup/test/cpu.stat 2>/dev/null | head -5
'
```

**K8s mapping (cgroup v2):**

| K8s field | cgroup v2 file | Notes |
|-----------|----------------|-------|
| `requests.cpu` | `cpu.weight` | 1 CPU = weight 10000 (via formula: weight = 1 + (1000 * milliCPU / 1024)) |
| `limits.cpu` | `cpu.max` | "quota period" in µs; limits.cpu 500m → "50000 100000" |
| `requests.memory` | (reservation only, no kernel file) | Used for scheduling placement |
| `limits.memory` | `memory.max` | Triggers OOM killer when exceeded |

---

## perf sched: Finding Scheduling Latency

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  apt-get install -y linux-tools-generic -q 2>/dev/null
  # Record scheduling events for 5 seconds:
  perf sched record -- sleep 5
  # Show per-task scheduling latency:
  perf sched latency 2>&1 | head -30
'
# Example output:
# -------------------------------------------------
#  Task                  |   Runtime ms  | Switches | Avg delay ms | Max delay ms |
# -------------------------------------------------
#  nginx:worker:1234     |     42.123    |    1203  |    0.021     |    5.432     |
#  kubelet:1100          |     18.432    |     412  |    0.009     |    0.213     |
# ...
# Max delay > 1ms on a latency-sensitive task → investigate CPU throttling or D state
```

```bash
# Check if a cgroup is being throttled:
docker run --rm --privileged --cgroupns=host ubuntu:24.04 bash -c '
  # For a Kubernetes pod:
  POD_CGROUP=$(cat /proc/$(pgrep sleep)/cgroup | grep cpu | cut -d: -f3)
  cat /sys/fs/cgroup${POD_CGROUP}/cpu.stat | grep throttled
'
# Output:
# nr_throttled 1247
# throttled_usec 324500000   ← 324ms of throttle time
# If throttled_usec is nonzero and growing: limits.cpu is too low
```

---

## Debugging

### Scenario 1: High load average but low CPU usage

Load average counts tasks in RUNNING + UNINTERRUPTIBLE state. High load with low CPU = many tasks in D state (I/O wait).

```bash
docker run --rm --privileged ubuntu:24.04 bash -c '
  # Load average vs CPU usage:
  uptime    # shows load average (1m, 5m, 15m)
  vmstat 1 3  # r=running, b=blocked (D state count)
  # Output: "b" column nonzero → I/O-blocked tasks → check iostat, nfsstat
  iostat -x 1 3 | grep -v "^$"
'
```

### Scenario 2: Container hitting CPU throttle (K8s limits too tight)

```bash
# From a node shell (kubectl debug node/ or ssh):
# Find the container's cgroup:
CONTAINER_ID=$(docker ps --no-trunc | grep myapp | awk '{print $1}')
CGROUP_PATH="/sys/fs/cgroup/kubepods/burstable/pod<uid>/${CONTAINER_ID}"
watch -n 1 'cat '"$CGROUP_PATH"'/cpu.stat | grep throttled'
# If nr_throttled increases every second: pod is hitting CPU limit
# Fix: increase limits.cpu or reduce requests (which affects weight proportionally)
```

### Scenario 3: Zombie processes accumulating

```bash
docker run --rm ubuntu:24.04 bash -c '
  # Zombie: exited child not yet waited by parent
  ps aux | awk '\''$8=="Z" {print $2, $11}'\''
  # Find parent of zombie:
  ZOMBIE_PID=1234
  PPID=$(cat /proc/$ZOMBIE_PID/status | grep PPid | awk '{print $2}')
  echo "Parent: $PPID"
  ls -la /proc/$PPID/exe  # What is the parent process?
  # If parent is containerized app: it is not calling wait() → memory leak in task_struct
  # Fix: parent must call waitpid(-1, NULL, WNOHANG) or install SIGCHLD handler
'
```

### Scenario 4: EEVDF latency cliff after kernel upgrade

If upgrading from 5.x to 6.6+ causes scheduling behavior change:

```bash
# Check which scheduler is active:
cat /sys/kernel/debug/sched/features 2>/dev/null | grep EEVDF
# or:
uname -r  # >= 6.6 → EEVDF default
# EEVDF may interact differently with cgroup cpu.weight values
# Previously nice-based weight tuning may need recalibration
# Check: perf sched latency output before/after to quantify
```

---

## Checkpoint

**Q1: Two threads in the same process call `malloc()` concurrently. How does the kernel prevent them from allocating the same virtual address range, given they share `mm_struct`?**

The kernel does not handle this — glibc's allocator does. `mm_struct` is shared, but `mmap()` calls that extend the heap are protected by `mm->mmap_lock` (a read-write semaphore). However, for small allocations, glibc's ptmalloc uses per-thread arenas — each thread allocates from its own arena, avoiding `mmap()` entirely for the common case. Only when arenas are exhausted does glibc call `brk()` or `mmap()` and contend on `mmap_lock`.

**Q2: A nice -20 task and a nice +19 task are on the same CPU. What fraction of CPU time does the nice +19 task get?**

Using the weight table: nice -20 weight = 88761, nice +19 weight = 15. Total weight = 88776. The nice +19 task gets weight/total = 15/88776 ≈ 0.017% of CPU time. Effectively it makes no progress when the high-priority task is runnable. This is by design — nice +19 is "lowest priority, run only when nothing else wants CPU."

**Q3: Why can a TASK_UNINTERRUPTIBLE process not be killed with `kill -9`?**

`kill -9` sends SIGKILL. Signal delivery for SIGKILL (and all signals) requires the target task to reach a point where it checks its signal_pending flag — specifically, when returning from a syscall or when interrupted out of TASK_INTERRUPTIBLE sleep. TASK_UNINTERRUPTIBLE waits on I/O inside the kernel with signals explicitly blocked (`set_current_state(TASK_UNINTERRUPTIBLE)` does not check signals). The kernel deliberately chose this: allowing a signal to interrupt kernel I/O mid-operation would leave file system or device driver data structures in an inconsistent, unrecoverable state.

**Q4: In CFS, if 100 tasks each with equal weight are on a single CPU, what is the minimum scheduling latency per task (time between consecutive CPU grants)?**

CFS schedules all tasks within `sched_latency_ns`. With 100 tasks and default `sched_latency_ns = 6ms`, the kernel scales it: `latency = max(sched_latency_ns, nr_running * sched_min_granularity_ns)`. With `sched_min_granularity_ns = 0.75ms` and 100 tasks: latency = max(6ms, 100 * 0.75ms) = 75ms. Each task gets a CPU slice of 75ms/100 = 0.75ms, and must wait up to 74.25ms between grants. For an interactive or latency-sensitive workload, this is catastrophic.

**Q5: A Kubernetes pod has `requests.cpu: 100m` and `limits.cpu: 200m`. Explain what kernel mechanism enforces each.**

`requests.cpu = 100m` translates to `cpu.weight`. The kubelet sets the cgroup weight proportionally; 100m in a system where 1000m = weight 1024 → weight ~102. This is a proportional share — the pod gets at least 100m CPU when others are competing, but can burst higher when CPU is idle. `limits.cpu = 200m` translates to `cpu.max = "20000 100000"` (20ms quota per 100ms period). This is a hard cap enforced by the kernel's CFS bandwidth controller: when the pod consumes 20ms of CPU in any 100ms window, it is throttled (removed from the runqueue) for the remainder of that period, regardless of whether other CPUs are idle.

---

## Real-time and Deadline Scheduling Policies

Beyond CFS/EEVDF (SCHED_NORMAL), Linux provides:

**SCHED_FIFO** and **SCHED_RR**: real-time policies with priorities 1–99 (higher = more urgent). RT tasks always preempt SCHED_NORMAL tasks. SCHED_FIFO runs until it blocks or yields; SCHED_RR has a time slice after which it round-robins among same-priority RT tasks. Requires `CAP_SYS_NICE` or `RLIMIT_RTPRIO` to set. Kubernetes does not set these by default — a container process claiming RT priority with capabilities could starve kubelet itself.

**SCHED_DEADLINE**: assigns each task a `runtime` / `deadline` / `period` triple. The kernel guarantees `runtime` nanoseconds of CPU within each `period`, with completion by `deadline`. Used for deterministic latency requirements (audio, industrial control). Admission control: kernel rejects if adding this task would exceed CPU capacity.

```bash
# View scheduling policy of running processes:
docker run --rm ubuntu:24.04 bash -c '
  # chrt shows/sets scheduling policy:
  apt-get install -y util-linux -q 2>/dev/null
  chrt -p 1   # → scheduling policy: SCHED_NORMAL, priority 0
  
  # ps output with scheduling class:
  ps -eo pid,cls,pri,ni,comm | head -15
  # CLS column: TS=SCHED_NORMAL, FF=SCHED_FIFO, RR=SCHED_RR, B=SCHED_BATCH, IDL=SCHED_IDLE
  
  # Find if any RT tasks are running:
  ps -eo pid,cls,comm | grep -E "^[[:space:]]*[0-9]+ (FF|RR)"
'
```

The `CONFIG_RT_GROUP_SCHED` kernel option allows cgroup-based RT bandwidth limiting — without it, a single cgroup with an RT task can monopolize all CPUs. Modern kernels default to limiting RT tasks to 95% of CPU time via `/proc/sys/kernel/sched_rt_runtime_us` (950000) per `/proc/sys/kernel/sched_rt_period_us` (1000000).
