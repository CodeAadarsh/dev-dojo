# Seccomp Profile Craft

A red team report landed in your inbox: *"We achieved container namespace escape on host-01 by calling unshare(CLONE_NEWUSER) from within a container. The kernel allowed it because seccomp was disabled."*

Your job: write a custom seccomp profile that blocks `unshare` (and `clone` with CLONE_NEWUSER flags) in all future deployments of this service — without breaking the application.

---

## Background: Seccomp and the BPF Kernel Filter

Seccomp (Secure Computing Mode) is a Linux kernel feature that filters which syscalls a process is allowed to make. Docker applies a default seccomp profile to every container that blocks ~44 dangerous syscalls out of ~350+ available.

The profile format Docker uses is JSON — a list of rules that map syscall names to actions:

```json
{
  "defaultAction": "SCMP_ACT_ERRNO",    ← block all syscalls not explicitly allowed
  "architectures": ["SCMP_ARCH_X86_64", "SCMP_ARCH_AARCH64"],
  "syscalls": [
    {
      "names": ["read", "write", "exit", ...],
      "action": "SCMP_ACT_ALLOW"         ← explicitly allow these
    },
    {
      "names": ["unshare"],
      "action": "SCMP_ACT_ERRNO",        ← explicit block (optional — covered by defaultAction)
      "errnoRet": 1                       ← errno 1 = EPERM
    }
  ]
}
```

```
Container process
        │
        │ syscall: unshare(CLONE_NEWUSER)
        ▼
   ┌──────────────────────────────────┐
   │  Kernel seccomp BPF filter       │
   │                                  │
   │  Is "unshare" in allow list? No  │
   │  → defaultAction: SCMP_ACT_ERRNO │
   └──────────────────────────────────┘
        │
        ▼ returns EPERM to process
        Process: "Operation not permitted"
```

---

## Why unshare is Dangerous in Containers

`unshare(CLONE_NEWUSER)` creates a new user namespace from within the current process. User namespaces allow a process to:
1. Remap its UIDs — become "root" in the new namespace
2. Use that "root" to gain additional capabilities
3. Chain namespace escapes: user NS → mount NS → host filesystem access

This is the basis of multiple container escape CVEs:
- **CVE-2022-0492** (Linux kernel cgroup escape): requires `unshare(CLONE_NEWUSER | CLONE_NEWCGROUP)`
- **runc CVE-2019-5736** chain: attacker calls `unshare` as part of the escape sequence

Blocking `unshare` doesn't prevent legitimate application work — typical web services, databases, and APIs never call `unshare`.

---

## The Two Profile Strategies

### Strategy A: Allowlist (most secure, hardest to build)

```json
{
  "defaultAction": "SCMP_ACT_ERRNO",
  "syscalls": [
    {"names": ["read","write","open","close","stat","..."], "action": "SCMP_ACT_ALLOW"}
  ]
}
```

Block everything by default; explicitly allow only what the application needs. Very secure, requires profiling the application first.

### Strategy B: Denylist (easier, matches Docker's default approach)

```json
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "syscalls": [
    {"names": ["unshare","keyctl","..."], "action": "SCMP_ACT_ERRNO"}
  ]
}
```

Allow everything by default; explicitly block dangerous syscalls. This is Docker's default profile approach. Less secure than allowlist but much easier to implement without breaking the application.

---

## The Scenario

A container `dojo-seccomp` is used for verification. The verify.sh:

1. Checks that your profile file exists at `/tmp/seccomp-profile.json`
2. Runs the container with `--security-opt seccomp=/tmp/seccomp-profile.json`
3. **Check A**: `unshare --user` inside the container returns EPERM (blocked)
4. **Check B**: normal syscalls (`read`, `write`, `ls`, `echo`) still work

---

## Mission

Your task (the exact conditions `verify.sh` checks):

1. Write a seccomp JSON profile to `/tmp/seccomp-profile.json`
2. The profile must block `unshare` (returns EPERM / exit code 1)
3. The profile must allow normal filesystem/process operations (ls, echo, sh work)

This is a **verifier** challenge — run `verify.sh` when done.

---

## Profile Skeleton

```json
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "architectures": [
    "SCMP_ARCH_X86_64",
    "SCMP_ARCH_AARCH64",
    "SCMP_ARCH_X86"
  ],
  "syscalls": [
    {
      "names": ["unshare"],
      "action": "SCMP_ACT_ERRNO",
      "errnoRet": 1
    }
  ]
}
```

This is a denylist profile: everything allowed except `unshare`. Simple, correct, and doesn't break the container.

Save it to `/tmp/seccomp-profile.json`.

---

## Testing Your Profile

```bash
# Test that unshare is blocked:
docker run --rm \
  --security-opt seccomp=/tmp/seccomp-profile.json \
  ubuntu:24.04 \
  unshare --user /bin/sh -c "echo escaped"
# Expected: unshare: unshare(0x10000000): Operation not permitted
# Exit code: 1

# Test that normal operations work:
docker run --rm \
  --security-opt seccomp=/tmp/seccomp-profile.json \
  ubuntu:24.04 \
  sh -c "echo hello && ls /bin && id"
# Expected: normal output, exit code 0
```

---

## The errnoRet Field

When a syscall is blocked with `SCMP_ACT_ERRNO`, the kernel returns a specific error number. `errnoRet: 1` is `EPERM` (Operation not permitted). You can also use:

- `errnoRet: 1` → EPERM (Operation not permitted)
- `errnoRet: 13` → EACCES (Permission denied)
- `errnoRet: 38` → ENOSYS (Function not implemented)

For seccomp blocking, `EPERM` (1) is the conventional choice — it's what the Linux kernel uses for `SCMP_ACT_ERRNO` by default.

---

## Advanced: Blocking clone with Flags

`unshare` ultimately calls the `clone` or `unshare` syscall with specific flags. For complete protection, you can block `clone` specifically for CLONE_NEWUSER:

```json
{
  "names": ["clone"],
  "action": "SCMP_ACT_ERRNO",
  "args": [
    {
      "index": 0,
      "value": 268435456,
      "op": "SCMP_CMP_MASKED_EQ",
      "valueTwo": 268435456
    }
  ]
}
```

`268435456` = `0x10000000` = `CLONE_NEWUSER`. This blocks `clone` only when CLONE_NEWUSER is set, allowing normal `fork()` / `clone()` for threads.

---

## Setup

```bash
bash courses/course-37-docker-internals/challenges/21-seccomp-profile-craft/setup.sh
```

After setup, the scenario is ready. Write your profile, then run verify.sh.
