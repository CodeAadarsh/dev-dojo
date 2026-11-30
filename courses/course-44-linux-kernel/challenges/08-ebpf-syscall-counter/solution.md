# Solution: eBPF Syscall Counter

## The Solution Script

Save this as `/opt/solution.bt` **inside the container** (`docker exec -it dojo-kernel-ebpf bash`):

```text
tracepoint:syscalls:sys_enter_execve
{
  @counts[comm] = count();
}

interval:s:10
{
  print(@counts);
  exit();
}
```

## Why Each Line

**`tracepoint:syscalls:sys_enter_execve`**

This is the attach point. The kernel places a tracepoint here on every `execve(2)` syscall entry — before the new program is loaded. It fires on every `fork+exec`, every shell command, every spawned process. It's a stable tracepoint (not a kprobe), so it survives kernel updates.

**`@counts[comm] = count()`**

`@counts` is a BPF hash map, keyed by `comm` (the current task name, from `task_struct->comm`). `count()` is a bpftrace built-in that atomically increments a per-CPU counter and aggregates at print time — it avoids lock contention on hot paths. You could also write `@counts[comm]++` for the same effect.

**`interval:s:10`**

A timer probe that fires once per 10 seconds in clock time. This is not wall-clock drift-sensitive; bpftrace schedules it via perf_event.

**`print(@counts)`**

Dumps the entire map to stdout, sorted descending by value. Format: `@counts[key]: value`.

**`exit()`**

Terminates the bpftrace program cleanly. Without it, the program would loop forever (the interval would keep firing every 10 seconds).

## Running It

```bash
# Inside the container
bpftrace /opt/solution.bt &
bash /opt/workload.sh
bash /opt/workload.sh
bash /opt/workload.sh
# Wait ~10s for the interval to fire
```

Expected output:
```text
@counts[ls]: 15
@counts[uname]: 15
@counts[cat]: 15
@counts[hostname]: 15
@counts[id]: 15
@counts[bash]: 3
```

Then run verify.sh from outside the container:
```bash
bash courses/course-44-linux-kernel/challenges/08-ebpf-syscall-counter/verify.sh
```

## Extensions

**Add filename of the executed binary:**
```text
tracepoint:syscalls:sys_enter_execve
{
  @by_binary[str(args->filename), comm] = count();
}
```

**Track per-UID:**
```text
tracepoint:syscalls:sys_enter_execve
{
  @by_uid[uid, comm] = count();
}
```

**Alert on high rate (> 10/s):**
```text
tracepoint:syscalls:sys_enter_execve
{
  @counts[comm]++;
}

interval:s:1
{
  print(@counts);
  clear(@counts);
}
```

## Connection to Production

The `execsnoop` tool from BCC (`apt install bpfcc-tools && execsnoop-bpfcc`) does exactly this but also captures `argv[0]`, PID, PPID, and exit code. Falco's default ruleset includes a rule that fires when a container executes a shell binary — implemented with the same tracepoint but filtered by container cgroup membership.
