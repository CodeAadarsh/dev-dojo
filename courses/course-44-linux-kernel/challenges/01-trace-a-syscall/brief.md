# Challenge 01 — Trace a Syscall

## Incident Brief

It's 02:30. A security audit has flagged an opaque binary on a production Kubernetes node:
`/opt/mystery`. No source code, no package metadata. The binary runs clean — no obvious
network calls, no persistence, no obvious writes. But the audit tool flagged it for
"excessive file access."

You have thirty minutes before the incident command wants a report: exactly which files
does this thing touch, and in what order? Then it gets quarantined.

---

## Your Mission

Inside the container, trace every file open the mystery binary performs. One of the paths
it tries to open is unusual — the path itself contains the flag.

**Flag format:** `KUBE{...}`

---

## Background: System Calls and strace

Every interaction between a user-space program and the Linux kernel happens through
**system calls** (syscalls). There are roughly 335 syscalls on x86-64. The ones programs
use most are:

| Syscall       | Purpose                                |
|---------------|----------------------------------------|
| `openat`      | Open or create a file (modern open)    |
| `read`        | Read bytes from a file descriptor      |
| `write`       | Write bytes to a file descriptor       |
| `close`       | Release a file descriptor              |
| `execve`      | Execute a program                      |
| `mmap`        | Map memory (used by dynamic linker)    |
| `brk`         | Extend the heap                        |

### What is strace?

`strace` is a Linux debugging utility that uses the **ptrace(2)** kernel interface to
intercept and record every syscall a process makes, plus the return values. When you run:

```
strace /opt/mystery
```

The kernel pauses the tracee at every syscall entry and exit, copies arguments and
return values to strace, then resumes it. The overhead is real (10–100x slower) but
for debugging it's invaluable.

**strace output format:**

```
openat(AT_FDCWD, "/etc/hostname", O_RDONLY) = 3
read(3, "dojo-kernel-syscall\n", 4096)  = 20
close(3)                                = 0
```

Each line is: `syscall(arg0, arg1, ...) = returnval`

- `AT_FDCWD` means "relative to the current working directory" (this is the normal case)
- `O_RDONLY` is the open flags (0 = read-only)
- Return value `= 3` is the file descriptor number; negative values are errors

### openat vs open

Modern Linux uses `openat(2)` instead of the classic `open(2)`. The difference:

```c
// Old: always relative to CWD
int fd = open("/etc/passwd", O_RDONLY);

// New: relative to dirfd, or CWD if AT_FDCWD
int fd = openat(AT_FDCWD, "/etc/passwd", O_RDONLY);
```

`openat` enables secure path resolution (you can lock a process to a subtree using
an open directory fd). Glibc's `fopen()`, bash's `cat`, everything — they all end up
calling `openat` today.

---

## macOS Note

`strace` is Linux-only. It relies on the `ptrace(2)` system call, which macOS replaces
with its own incompatible `ptrace`. This challenge runs inside the Docker container —
that's your Linux environment.

```bash
# From your Mac, enter the container
docker exec -it dojo-kernel-syscall bash
```

---

## Two Extraction Paths

### Path 1: strace (easiest)

```bash
# Trace all syscalls (noisy)
strace /opt/mystery

# Filter to only file-open syscalls
strace -e trace=openat /opt/mystery

# Also capture stderr (strace output) to a file
strace -e trace=openat -o /tmp/trace.txt /opt/mystery
cat /tmp/trace.txt
```

Look for `openat` calls where the second argument is an unusual path.

### Path 2: bpftrace (bonus — requires kernel BPF support)

```bash
# Requires bpftrace installed
apt-get install -y bpftrace

# Trace openat for a specific command
bpftrace -e 'tracepoint:syscalls:sys_enter_openat /comm == "mystery"/ {
  printf("%s\n", str(args->filename));
}'
```

bpftrace attaches to kernel tracepoints rather than using ptrace — much lower overhead,
no process pause. Useful when you can't afford to slow down the target.

---

## Key strace Flags

| Flag                  | Effect                                              |
|-----------------------|-----------------------------------------------------|
| `-e trace=openat`     | Only show openat syscalls                           |
| `-e trace=file`       | Show all file-related syscalls (open, stat, etc.)   |
| `-f`                  | Follow forks/threads                                |
| `-o /tmp/out.txt`     | Write output to file                                |
| `-s 256`              | Show up to 256 chars of string arguments            |
| `-T`                  | Show time spent in each syscall                     |
| `-tt`                 | Show wall-clock timestamp (microseconds)            |
| `-p <pid>`            | Attach to a running process by PID                  |

---

## Why This Matters in Production

At SAP/Kubernetes scale, understanding syscall patterns is fundamental to:

1. **Security auditing** — `seccomp` profiles block dangerous syscalls. You need to know
   which syscalls an app uses before writing a whitelist.
2. **Performance profiling** — excessive `stat()` calls on cold paths cause latency.
3. **Debugging** — when an app says "permission denied" but no log explains why,
   `strace -e trace=file` immediately shows the denied path.
4. **Container security** — Falco and Tetragon both build on the same kernel tracing
   infrastructure. Understanding strace makes their alerts interpretable.

---

## Finding the Flag

After running `strace -e trace=openat /opt/mystery`, scan the output. Most paths are
normal (`/etc/hostname`, `/proc/version`). One path is very unusual. That path **is**
the flag — not inside the file, the path name itself contains `KUBE{...}`.

---

## Submitting

Copy the flag value from the path:

```
KUBE{strace_reveals_every_syscall}
```

Enter it in the dojo UI. The SHA256 of the correct flag matches `flag.sha256`.
