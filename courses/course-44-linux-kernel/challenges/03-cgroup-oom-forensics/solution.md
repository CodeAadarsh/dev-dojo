# Solution — Cgroup OOM Forensics

## Step 1: Setup

```bash
bash courses/course-44-linux-kernel/challenges/03-cgroup-oom-forensics/setup.sh
```

## Step 2: Enter the container

```bash
docker exec -it dojo-kernel-oom bash
```

## Step 3: Read the hint

```bash
cat /etc/dojo-oom-hint
```

This tells you to investigate `/sys/fs/cgroup/dojo-oom-lab/` and look in `/root/.dojo/`.

## Step 4: Inspect the cgroup

```bash
# How much memory is the process currently using?
cat /sys/fs/cgroup/dojo-oom-lab/memory.current
# Example output: 41943040  (40MB)

# What is the hard limit?
cat /sys/fs/cgroup/dojo-oom-lab/memory.max
# Output: 52428800  (50MB)

# What is the soft limit?
cat /sys/fs/cgroup/dojo-oom-lab/memory.high
# Output: 46137344  (44MB — close to current usage)

# Check OOM event counters
cat /sys/fs/cgroup/dojo-oom-lab/memory.events
# Output:
# low 0
# high 0
# max 0
# oom 0
# oom_kill 0

# Check PSI memory pressure
cat /sys/fs/cgroup/dojo-oom-lab/memory.pressure
# Output (approximate):
# some avg10=0.00 avg60=0.00 avg300=0.00 total=0
# full avg10=0.00 avg60=0.00 avg300=0.00 total=0
```

## Step 5: Identify the process in the cgroup

```bash
cat /sys/fs/cgroup/dojo-oom-lab/cgroup.procs
# Output: a PID number, e.g. 42

PID=$(cat /sys/fs/cgroup/dojo-oom-lab/cgroup.procs | head -1)
cat /proc/${PID}/status | grep -E 'Name|VmRSS|VmPeak'
# Output:
# Name:   python3
# VmPeak:  41984 kB
# VmRSS:   40960 kB
```

## Step 6: Confirm which cgroup the process belongs to

```bash
cat /proc/${PID}/cgroup
# Output: 0::/dojo-oom-lab
```

## Step 7: Follow the hint to the evidence file

The hint says PSI evidence was captured and stored in `/root/.dojo/`. List it:

```bash
ls /root/.dojo/
# Output: psi-evidence.txt

cat /root/.dojo/psi-evidence.txt
```

**Flag:** `KUBE{psi_sees_the_stall}`

## Full command chain

```bash
docker exec -it dojo-kernel-oom bash
cat /etc/dojo-oom-hint
cat /sys/fs/cgroup/dojo-oom-lab/memory.current
cat /sys/fs/cgroup/dojo-oom-lab/memory.pressure
ls /root/.dojo/
cat /root/.dojo/psi-evidence.txt
```

## Explanation

The challenge simulates a pre-OOM scenario: a process is consuming 40MB against a
50MB limit. PSI would start showing stall data as the process approaches `memory.high`
and the kernel begins reclaiming pages. By knowing where PSI evidence is stored
(`memory.pressure` and secondary evidence files), you can reconstruct what happened
even after the pod is gone.

In a real K8s incident, you would look at cadvisor metrics for the cgroup's historical
`container_memory_working_set_bytes` and `container_oom_events_total` from your
Prometheus/Grafana stack, then corroborate with node-level PSI data.
