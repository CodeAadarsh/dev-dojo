# Solution: Seccomp Profile Craft

## Step 1 — Write the seccomp profile

Create `/tmp/seccomp-profile.json` with a denylist profile that blocks `unshare`:

```bash
cat > /tmp/seccomp-profile.json <<'EOF'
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
EOF
```

Key decisions:
- `defaultAction: SCMP_ACT_ALLOW` — allow all syscalls not explicitly listed (denylist approach)
- `names: ["unshare"]` — target the specific dangerous syscall
- `action: SCMP_ACT_ERRNO` — return an error when called
- `errnoRet: 1` — errno 1 = EPERM (Operation not permitted)

## Step 2 — Verify unshare is blocked

```bash
docker run --rm \
  --security-opt seccomp=/tmp/seccomp-profile.json \
  ubuntu:24.04 \
  unshare --user /bin/sh -c "echo escaped"
```

Expected output:
```
unshare: unshare(0x10000000): Operation not permitted
```

Exit code: 1 (non-zero). The `unshare` syscall returned EPERM.

## Step 3 — Verify normal operations work

```bash
docker run --rm \
  --security-opt seccomp=/tmp/seccomp-profile.json \
  ubuntu:24.04 \
  sh -c "echo hello && ls /bin/sh && id"
```

Expected output:
```
hello
/bin/sh
uid=0(root) gid=0(root) groups=0(root)
```

Exit code: 0. Normal operations are unaffected.

## Step 4 — Run the verifier

```bash
bash courses/course-37-docker-internals/challenges/21-seccomp-profile-craft/verify.sh
```

**Flag:** `KUBE{seccomp_returns_eperm}`

---

## How the BPF Filter Works

When Docker applies a seccomp profile, it compiles the JSON into a BPF (Berkeley Packet Filter) program and installs it via `prctl(PR_SET_SECCOMP, SECCOMP_MODE_FILTER, ...)`.

The BPF program runs in the kernel every time the container process makes a syscall:

```
Container: unshare(CLONE_NEWUSER)
                   │
           ────────┼──── enters kernel
                   │
           ┌───────▼────────────────────────┐
           │  BPF seccomp filter             │
           │  if (syscall_nr == UNSHARE)     │
           │    return SECCOMP_RET_ERRNO(1)  │  ← our rule
           │  else                           │
           │    return SECCOMP_RET_ALLOW     │  ← defaultAction
           └────────────────────────────────┘
                   │
           ────────┼──── returns to userspace
                   │
           Process: returns -1, errno=EPERM
```

The filter runs before the syscall executes — the kernel never actually calls `sys_unshare`. This is why seccomp is more reliable than capability stripping: even with `CAP_SYS_ADMIN`, if seccomp blocks the syscall, it doesn't run.

---

## Advanced: Blocking clone with CLONE_NEWUSER flag

For complete protection, also block `clone` when CLONE_NEWUSER is set:

```json
{
  "defaultAction": "SCMP_ACT_ALLOW",
  "architectures": ["SCMP_ARCH_X86_64", "SCMP_ARCH_AARCH64", "SCMP_ARCH_X86"],
  "syscalls": [
    {
      "names": ["unshare"],
      "action": "SCMP_ACT_ERRNO",
      "errnoRet": 1
    },
    {
      "names": ["clone"],
      "action": "SCMP_ACT_ERRNO",
      "errnoRet": 1,
      "args": [
        {
          "index": 0,
          "value": 268435456,
          "op": "SCMP_CMP_MASKED_EQ",
          "valueTwo": 268435456
        }
      ]
    },
    {
      "names": ["clone3"],
      "action": "SCMP_ACT_ERRNO",
      "errnoRet": 1,
      "args": [
        {
          "index": 0,
          "value": 268435456,
          "op": "SCMP_CMP_MASKED_EQ",
          "valueTwo": 268435456
        }
      ]
    }
  ]
}
```

`268435456 = 0x10000000 = CLONE_NEWUSER`. The `SCMP_CMP_MASKED_EQ` operator checks: `(arg & valuetwo) == value` — meaning "block clone if CLONE_NEWUSER bit is set, regardless of other flags."

This blocks `clone3` (the newer `clone` variant) too, which attackers use to bypass `clone` filters.

---

## Attacker's View

A sophisticated attacker who finds themselves in a container first tests for seccomp:

```bash
# Quick seccomp check from inside a container
grep -c "Seccomp: 2" /proc/self/status 2>/dev/null
# 1 = seccomp filtering active
# 0 = no seccomp (or mode 1 = strict)

# Try unshare to test for CLONE_NEWUSER blocking
unshare --user id 2>&1
# "Operation not permitted" → seccomp or capability block
# "uid=0(root)" → no blocking → potential escape vector
```

Knowing the difference between "seccomp block" and "capability block" matters:
- `EPERM` from seccomp: `strace unshare --user id 2>&1 | grep unshare` shows `EPERM` before any syscall completes
- `EPERM` from capabilities: same error code but different audit trail

---

## Hardening Preview

**Docker's default seccomp profile** (the one applied when you don't specify `--security-opt seccomp=unconfined`) already blocks ~44 syscalls including `add_key`, `keyctl`, `request_key`, `mbind`, `migrate_pages`, `move_pages`, `nice`, `ioprio_set`, and several others. It notably does NOT block `unshare` in all older versions.

**Kubernetes seccomp** (1.19+ stable):

```yaml
spec:
  securityContext:
    seccompProfile:
      type: Localhost
      localhostProfile: profiles/my-custom-profile.json
```

Or use the built-in `RuntimeDefault`:

```yaml
spec:
  securityContext:
    seccompProfile:
      type: RuntimeDefault   # uses containerd's default profile
```

**Production best practice**: generate a minimal allowlist profile using `strace` during development:

```bash
# Profile your application's syscalls
strace -c -f -S name ./your-app 2>&1 | tail -30
# Generate a whitelist profile from the results
```

Tools like `oci-seccomp-bpf-hook` and `Falco` can automate this.
