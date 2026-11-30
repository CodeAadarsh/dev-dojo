# Challenge 03 — Cgroup OOM Forensics

## Incident Brief

It is 03:17. A PagerDuty alert fires: `KubePodOOMKilled` in the `payments` namespace.
The on-call engineer finds the pod is gone. Kubelet logs show the container was killed
by the OOM killer. The runbook says to check the cgroup, but no one on the team knows
how to read cgroup memory files.

The kernel kept a record. PSI (Pressure Stall Information) showed full stalls for 2
seconds before the kill. `memory.events` shows an `oom_kill` counter. But the on-call
engineer stared at `/sys/fs/cgroup/` and saw only cryptic numbers.

This challenge teaches you to read that record.

---

## Your Environment

A container named `dojo-kernel-oom` is running. Inside, a process has been placed into
a cgroup at `/sys/fs/cgroup/dojo-oom-lab/` with a 50MB memory limit. It is consuming
roughly 40MB — close to the edge.

Enter the container:

```bash
docker exec -it dojo-kernel-oom bash
```

Start reading:

```bash
cat /etc/dojo-oom-hint
```

Follow the investigation path in the hint to find the flag in `/root/.dojo/`.

---

## Background: Cgroup v2 Memory Controller

Cgroup v2 (unified hierarchy) uses a single directory tree under `/sys/fs/cgroup/`.
Every directory is a cgroup. The files inside are the knobs and gauges for that cgroup.

### Key memory files

| File                  | What it means                                                        |
|-----------------------|----------------------------------------------------------------------|
| `memory.max`          | Hard memory limit in bytes. Exceeding this triggers OOM kill.       |
| `memory.high`         | Soft limit. Triggers aggressive reclaim but not kill.               |
| `memory.current`      | Current memory usage in bytes.                                      |
| `memory.min`          | Guaranteed minimum — kernel will not reclaim below this.           |
| `memory.low`          | Best-effort minimum — kernel reclaims last.                        |
| `memory.swap.max`     | Swap limit for this cgroup.                                         |
| `memory.events`       | Counters: high, max, oom, oom_kill, etc.                           |
| `memory.pressure`     | PSI data for this cgroup.                                          |
| `memory.stat`         | Detailed breakdown: anon, file, slab, cache, etc.                  |

### memory.max vs memory.high

```
memory.high:   44040192   (42MB — soft ceiling, triggers reclaim)
memory.max:    52428800   (50MB — hard ceiling, triggers OOM kill)
```

When usage exceeds `memory.high`, the kernel starts aggressively reclaiming pages
but lets the process continue. This is your warning zone.

When usage exceeds `memory.max`, the kernel invokes the OOM killer against the
cgroup. The process dies, and `memory.events`'s `oom_kill` counter increments.

In Kubernetes:
- `resources.requests.memory` influences cgroup `memory.min` / scheduling
- `resources.limits.memory` sets `memory.max`

---

## PSI — Pressure Stall Information

PSI was added in Linux 4.20. It measures how much time tasks are stalled waiting
for a resource (CPU, memory, I/O). It is the best signal for resource pressure.

### PSI format

```bash
cat /sys/fs/cgroup/dojo-oom-lab/memory.pressure
```

Output:

```
some avg10=12.34 avg60=5.67 avg300=1.23 total=4567890
full avg10=8.90 avg60=3.45 avg300=0.78 total=2345678
```

**some**: at least one task in the cgroup was stalled for memory, but other tasks
could run. `avg10` is the percentage of time over the last 10 seconds.

**full**: ALL runnable tasks in the cgroup were stalled simultaneously. This is a
critical signal — when `full avg10` is high, the entire workload is frozen waiting
for memory reclaim.

**total**: cumulative stall time in microseconds since cgroup creation.

### Interpreting PSI

| Scenario                        | What you see                               |
|---------------------------------|--------------------------------------------|
| Healthy                         | `some avg10=0.00`, `full avg10=0.00`       |
| Light memory pressure           | `some avg10=1-5`, `full avg10=0.00`        |
| Heavy pressure (pre-OOM)        | `some avg10=50+`, `full avg10=20+`         |
| System frozen waiting for reclaim| `full avg10=80-100`                       |

---

## memory.events — The OOM Audit Log

```bash
cat /sys/fs/cgroup/dojo-oom-lab/memory.events
```

Output:

```
low 0
high 42
max 7
oom 1
oom_kill 1
oom_group_kill 0
```

| Counter        | Meaning                                                        |
|----------------|----------------------------------------------------------------|
| `high`         | Times reclaim was triggered by exceeding memory.high          |
| `max`          | Times the cgroup hit memory.max                               |
| `oom`          | Times OOM condition was detected                              |
| `oom_kill`     | Times the OOM killer sent SIGKILL                             |
| `oom_group_kill`| Times all tasks in cgroup were killed (oom_group=1 required) |

---

## Finding Which Process is in a Cgroup

```bash
# List all PIDs in the cgroup
cat /sys/fs/cgroup/dojo-oom-lab/cgroup.procs

# For each PID, look at status
PID=$(cat /sys/fs/cgroup/dojo-oom-lab/cgroup.procs | head -1)
cat /proc/${PID}/status
```

You will see:
```
Name:   python3
VmRSS:  40960 kB    (resident set size — actual physical RAM used)
VmPeak: 41472 kB    (peak virtual memory)
```

You can also find which cgroup any process belongs to:

```bash
cat /proc/${PID}/cgroup
```

Output:
```
0::/dojo-oom-lab
```

The `0::` prefix is cgroup v2. The path after `::` is the cgroup path relative
to the cgroup v2 root.

---

## Discovery Path

1. Enter the container: `docker exec -it dojo-kernel-oom bash`
2. Read the hint: `cat /etc/dojo-oom-hint`
3. Inspect the cgroup:
   ```bash
   cat /sys/fs/cgroup/dojo-oom-lab/memory.current
   cat /sys/fs/cgroup/dojo-oom-lab/memory.max
   cat /sys/fs/cgroup/dojo-oom-lab/memory.pressure
   cat /sys/fs/cgroup/dojo-oom-lab/memory.events
   ```
4. The hint mentions PSI evidence was captured. The hint also mentions `/root/.dojo/`.
5. Read the evidence file — it contains the flag.

---

## Connection to Kubernetes

Kubernetes exposes these metrics in multiple ways:

- **cadvisor** scrapes `memory.current`, `memory.events` and exposes them as
  `container_memory_working_set_bytes`, `container_oom_events_total`, etc.
- **node exporter** exports host-level PSI as `node_pressure_memory_*` metrics.
- **kubelet** reads `memory.events.oom_kill` to emit `KubePodOOMKilled` events.

In practice, when you see `OOMKilled` in `kubectl describe pod`, the kubelet found
`oom_kill > 0` in the pod's cgroup and set the container's `reason: OOMKilled`.

The PSI data (`memory.pressure`) is not yet surfaced by kubelet but is available
via `/sys/fs/cgroup/kubepods/...` on the node directly — extremely useful for
SRE-level diagnostics.
