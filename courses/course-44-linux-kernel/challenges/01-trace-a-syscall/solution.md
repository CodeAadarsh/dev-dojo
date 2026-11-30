# Solution — Trace a Syscall

## Step 1: Run setup (on your Mac)

```bash
bash courses/course-44-linux-kernel/challenges/01-trace-a-syscall/setup.sh
```

## Step 2: Enter the container

```bash
docker exec -it dojo-kernel-syscall bash
```

## Step 3: Run the binary naively first

```bash
/opt/mystery
```

Output:
```
Access denied. The file exists in another dimension.
```

The binary runs fine but gives nothing away from its output.

## Step 4: Trace it with strace

```bash
strace -e trace=openat /opt/mystery
```

You will see output similar to:

```
openat(AT_FDCWD, "/etc/ld.so.cache", O_RDONLY|O_CLOEXEC) = 3
openat(AT_FDCWD, "/lib/x86_64-linux-gnu/libc.so.6", O_RDONLY|O_CLOEXEC) = 3
openat(AT_FDCWD, "/etc/hostname", O_RDONLY) = 3
openat(AT_FDCWD, "/proc/version", O_RDONLY) = 3
openat(AT_FDCWD, "/etc/os-release", O_RDONLY) = 3
openat(AT_FDCWD, "/proc/kernel/secrets/the_flag_is_KUBE{strace_reveals_every_syscall}", O_RDONLY) = -1 ENOENT (No such file or directory)
Access denied. The file exists in another dimension.
+++ exited with 0 +++
```

The sixth `openat` call tries to open a path that does not exist (`= -1 ENOENT`).
The path itself contains the flag.

## Step 5: Extract the flag

The flag is embedded in the path:

```
/proc/kernel/secrets/the_flag_is_KUBE{strace_reveals_every_syscall}
```

**Flag:** `KUBE{strace_reveals_every_syscall}`

## Alternative: Save trace to file and grep

```bash
strace -e trace=openat -o /tmp/trace.txt /opt/mystery
grep KUBE /tmp/trace.txt
```

## Alternative: strace with wider string width

By default strace truncates long strings. Use `-s 300` to be safe with long paths:

```bash
strace -e trace=openat -s 300 /opt/mystery
```

## Bonus: bpftrace approach

```bash
apt-get install -y bpftrace

bpftrace -e '
tracepoint:syscalls:sys_enter_openat {
  printf("%s -> %s\n", comm, str(args->filename));
}
' &

/opt/mystery
```

The bpftrace probe attaches to the kernel tracepoint directly, with zero ptrace overhead.
You will see the same unusual path in the output.

## Why the binary uses openat and not open

Since glibc 2.26, all libc file I/O calls route through `openat(AT_FDCWD, path, flags)`
instead of the deprecated `open(path, flags)` syscall. This is transparent to code but
visible in strace. If you do not see `open()` calls — that is why.
