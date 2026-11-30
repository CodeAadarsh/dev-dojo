# Challenge 04 — Scheduler Starvation

## Incident Brief

It is 14:30 on a Tuesday. A Slack alert fires: `P99 latency > 2s` on the payments
API service. Your colleague in SRE says the node's load average looks fine — CPU
isn't saturated at the host level. But `top` shows the API server process consuming
only 8-10% CPU while a batch job next to it is pegged at 85%.

The node is running cgroup v2. The batch job was recently migrated to the same node
to "save costs." Nobody set CPU limits.

The problem: the batch job has `cpu.weight=800`. The API server has `cpu.weight=100`.
The CFS scheduler gives CPU time proportional to weight. The hog is getting 8x the
CPU time of the victim, starving it.

Your job: fix the cgroup configuration to restore fairness.

---

## Background: The Linux CPU Scheduler

### CFS — Completely Fair Scheduler (pre-6.6)

Linux used CFS from 2.6.23 to 6.5. CFS uses a red-black tree ordered by "virtual
runtime" (vruntime). Tasks with lower vruntime get scheduled next. The scheduler
advances each task's vruntime at a rate inversely proportional to its `cpu.weight`.

A task with `cpu.weight=200` accumulates vruntime at half the rate of a task with
`cpu.weight=100`. So for every 100ms of wall time where both are runnable, the
higher-weight task gets ~67ms and the lower-weight gets ~33ms.

### EEVDF — Earliest Eligible Virtual Deadline First (6.6+)

Linux 6.6 replaced CFS with EEVDF. The algorithm is more theoretically sound and
handles latency-sensitive tasks better, but the user-facing interface (`cpu.weight`,
`cpu.max`, `cpu.stat`) is identical. The fix is the same.

---

## cpu.weight — Proportional Shares

```bash
cat /sys/fs/cgroup/dojo-sched-hog/cpu.weight    # 800
cat /sys/fs/cgroup/dojo-sched-victim/cpu.weight  # 100
```

**How shares work:**

```
hog share   = 800 / (800 + 100) = 88.9%
victim share = 100 / (800 + 100) = 11.1%
```

The API server gets only 11% of CPU time. If a request handler needs 500ms of CPU,
it now takes ~4.5 seconds of wall time. That's your P99 latency spike.

**Valid range:** 1 to 10000. Default: 100.

**Kubernetes mapping:**
```yaml
resources:
  requests:
    cpu: "500m"   # translates to cpu.weight = 50 (500 * 100 / 1000)
  limits:
    cpu: "1"      # translates to cpu.max: 100000 100000 (100% of 1 CPU)
```

---

## cpu.max — Hard Throttle

`cpu.weight` is relative — it only matters when multiple cgroups compete. If the
batch job is the only thing running, it will use 100% of CPU regardless of weight.

`cpu.max` is an absolute cap: `quota period` in microseconds.

```
max 100000      = unlimited (default)
50000 100000    = 50ms per 100ms = 50% of one CPU
200000 1000000  = 200ms per 1000ms = 20% of one CPU
```

The kernel uses a token-bucket algorithm: each period, the cgroup gets `quota`
microseconds of CPU time. If it exhausts the quota, all tasks in the cgroup are
throttled (sleeping) for the rest of the period.

You can observe throttling:

```bash
cat /sys/fs/cgroup/dojo-sched-hog/cpu.stat
```

```
usage_usec 123456789
user_usec 98765432
system_usec 24691357
nr_periods 10000
nr_throttled 4500
throttled_usec 180000000
```

`nr_throttled` / `nr_periods` = 45% of periods the cgroup was throttled. This is
the K8s "CPU throttling" metric: `container_cpu_cfs_throttled_periods_total`.

---

## Diagnosing Scheduler Starvation

### Step 1: Find the cgroups

```bash
# From inside the container
ls /sys/fs/cgroup/
# Look for dojo-sched-hog and dojo-sched-victim
```

### Step 2: Read current weights

```bash
cat /sys/fs/cgroup/dojo-sched-hog/cpu.weight
cat /sys/fs/cgroup/dojo-sched-victim/cpu.weight
```

Compute the ratio: if hog is 800 and victim is 100, the hog gets 8x more CPU.

### Step 3: Read cpu.stat for evidence of past starvation

```bash
cat /sys/fs/cgroup/dojo-sched-victim/cpu.stat
# Look at usage_usec — if it's very low relative to wall time, it's being starved
```

### Step 4: Fix it

**Option A — Reduce hog weight:**
```bash
echo 100 > /sys/fs/cgroup/dojo-sched-hog/cpu.weight
```

**Option B — Raise victim weight:**
```bash
echo 400 > /sys/fs/cgroup/dojo-sched-victim/cpu.weight
```

**Option C — Both (most practical):**
```bash
echo 100 > /sys/fs/cgroup/dojo-sched-hog/cpu.weight
echo 100 > /sys/fs/cgroup/dojo-sched-victim/cpu.weight
```

**Add cpu.max to cap the hog absolutely:**
```bash
echo "50000 100000" > /sys/fs/cgroup/dojo-sched-hog/cpu.max
# Now even if victim is gone, hog cannot use more than 50% of one CPU
```

---

## Verifier Requirements

The `verify.sh` script checks:

1. `dojo-sched-hog/cpu.weight` <= 200
2. `dojo-sched-victim/cpu.weight` >= 100
3. Ratio of hog to victim weight <= 2:1 (hog weight * 100 / victim weight <= 200)
4. `dojo-sched-hog/cpu.max` is not `max 100000` (a real quota must be set)

Any value satisfying all four constraints passes. Example valid configurations:

| hog weight | victim weight | hog cpu.max    | Passes? |
|------------|---------------|----------------|---------|
| 100        | 100           | 50000 100000   | Yes     |
| 200        | 100           | 100000 100000  | Yes     |
| 100        | 200           | 50000 100000   | Yes     |
| 201        | 100           | 50000 100000   | No (hog too high) |
| 100        | 50            | 50000 100000   | No (victim too low) |
| 100        | 100           | max 100000     | No (no quota) |

---

## Connection to Kubernetes

Kubernetes translates Pod resource specs into cgroup knobs:

```yaml
resources:
  requests:
    cpu: "250m"   # cpu.weight = 25
  limits:
    cpu: "500m"   # cpu.max = 50000 100000
```

**Common K8s CPU issues:**

1. **CPU throttling** — limits set too low. `container_cpu_cfs_throttled_periods_total`
   is high. Fix: raise `limits.cpu`.

2. **Noisy neighbour** — another pod on the same node has high requests (high weight)
   with no limits (no cpu.max). Fix: set limits on the noisy pod.

3. **QoS class** — `Guaranteed` pods get equal weight by default. `Burstable` and
   `BestEffort` pods get lower weight, making them vulnerable to starvation.

4. **CPU Manager** — kubelet's CPU manager can pin Guaranteed pods to specific cores
   (static policy), completely bypassing CFS for those cores. This is what high-
   frequency trading and latency-sensitive AI inference pods use.

Understanding these mappings is essential at SRE-2 level: when an on-call alert
fires for CPU throttling or latency, knowing the cgroup path from the pod name and
reading `cpu.stat` directly can shave 15 minutes off a response time.
