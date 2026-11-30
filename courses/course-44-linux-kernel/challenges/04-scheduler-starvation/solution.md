# Solution — Scheduler Starvation

## Step 1: Setup

```bash
bash courses/course-44-linux-kernel/challenges/04-scheduler-starvation/setup.sh
```

## Step 2: Enter the container and read the scenario

```bash
docker exec -it dojo-kernel-sched bash
cat /opt/challenge/README.txt
```

## Step 3: Inspect the current state

```bash
# Read current weights
cat /sys/fs/cgroup/dojo-sched-hog/cpu.weight
# Output: 800

cat /sys/fs/cgroup/dojo-sched-victim/cpu.weight
# Output: 100

# Compute the problem: 800:100 = 8:1 ratio. Hog gets 88.9% of CPU time.

# Read cpu.max (should be default unlimited)
cat /sys/fs/cgroup/dojo-sched-hog/cpu.max
# Output: max 100000  (unlimited)

# Check cpu.stat for any usage evidence
cat /sys/fs/cgroup/dojo-sched-hog/cpu.stat
cat /sys/fs/cgroup/dojo-sched-victim/cpu.stat
```

## Step 4: Fix the configuration

```bash
# Reduce hog weight to equal the victim
echo 100 > /sys/fs/cgroup/dojo-sched-hog/cpu.weight

# Confirm victim weight is still 100 (do not reduce it)
cat /sys/fs/cgroup/dojo-sched-victim/cpu.weight
# Output: 100

# Add a hard CPU cap on the hog: 50ms per 100ms = 50% of one CPU
echo "50000 100000" > /sys/fs/cgroup/dojo-sched-hog/cpu.max
```

## Step 5: Confirm the fix

```bash
# Verify new weights
cat /sys/fs/cgroup/dojo-sched-hog/cpu.weight
# Output: 100

cat /sys/fs/cgroup/dojo-sched-victim/cpu.weight
# Output: 100

# Verify cpu.max
cat /sys/fs/cgroup/dojo-sched-hog/cpu.max
# Output: 50000 100000

# Ratio: 100:100 = 1:1 — both cgroups get equal CPU time when competing
```

## Step 6: Run verify.sh from your Mac

```bash
bash courses/course-44-linux-kernel/challenges/04-scheduler-starvation/verify.sh
```

Expected output:
```
=== Verifier: Scheduler Starvation ===

[1/4] Checking container is running...
      PASS: container is running
[2/4] Checking dojo-sched-hog cpu.weight...
      PASS: dojo-sched-hog cpu.weight = 100 (<= 200)
[3/4] Checking dojo-sched-victim cpu.weight...
      PASS: dojo-sched-victim cpu.weight = 100 (>= 100)
      Checking weight ratio...
      PASS: weight ratio 100:100 is within 2:1
[4/4] Checking dojo-sched-hog cpu.max is set...
      PASS: dojo-sched-hog cpu.max = '50000 100000' (quota set)

All checks passed!

Flag: KUBE{cpu_weight_tames_the_hog}
```

## Alternative valid solution (keep hog higher but cap with cpu.max)

```bash
# Hog at 200, victim at 100 — still 2:1, still passes verifier
echo 200 > /sys/fs/cgroup/dojo-sched-hog/cpu.weight
echo 100 > /sys/fs/cgroup/dojo-sched-victim/cpu.weight
echo "50000 100000" > /sys/fs/cgroup/dojo-sched-hog/cpu.max
```

## Why cpu.max is necessary even after fixing weights

Weights are relative. If the victim cgroup is idle (no runnable tasks), the hog
can still use 100% of CPU — the kernel gives idle share to whoever wants it. This
is correct behavior and usually desired (CPU is not wasted).

But in production, you want a hard guarantee: the batch job cannot spike and cause
latency even during quiet periods. `cpu.max` provides that absolute ceiling regardless
of what else is running. This maps directly to Kubernetes `resources.limits.cpu`.
