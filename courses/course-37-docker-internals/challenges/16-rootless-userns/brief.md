# Rootless Userns

The security team just rejected your container deployment because it runs as root. "Make it rootless," they said. You push back: "But it *needs* root inside the container to bind port 80." The review comment comes back: "That's exactly the attack surface. With user namespaces, the container's root isn't the host's root."

Time to understand what that actually means at the kernel level.

---

## Background: The Problem with Root

A standard Docker container process runs as UID 0 — root — inside the container, and by default that maps directly to UID 0 on the host kernel. If the container breaks out (via a kernel exploit, volume mount escape, or misconfigured privilege), it's already root on the host. No privilege escalation needed.

User namespaces break this link. The kernel lets you create a process that *thinks* it's root (uid 0) inside its own private uid namespace, but on the host that process is actually a completely unprivileged user like `nobody` (uid 65534).

---

## The uid_map File — The Kernel's Translation Table

Every process's user namespace is described by `/proc/<pid>/uid_map`. This file contains rows in the format:

```
<id-inside-ns>   <id-outside-ns>   <length>
```

A mapping of `0 65534 1` means:

```
uid 0 (root) inside the namespace
        │
        ▼ kernel translates
uid 65534 (nobody) outside the namespace (on the host)
```

```
  User Namespace (child process)         Host / Parent Namespace
  ┌─────────────────────────────┐        ┌────────────────────────────┐
  │  uid 0  = "root"            │        │  uid 65534 = "nobody"      │
  │  uid 1  = "daemon"          │◄──────►│  uid 65535 = unmapped      │
  │                             │        │  uid 0     = real root      │
  │  writes files, binds sockets│        │  (completely separate!)     │
  └─────────────────────────────┘        └────────────────────────────┘
              /proc/<child-pid>/uid_map shows the translation
```

The child believes it has full root power. The kernel disagrees — any syscall that would affect the host's privileged state (mounting arbitrary filesystems, changing system-wide settings, etc.) is blocked. The process can only act with the permissions of uid 65534 on the host.

---

## The Scenario

A privileged container `dojo-userns` has been started. Inside it, a background process was launched inside a **user namespace** using `unshare --user --map-root-user`. That process believes it is root (uid 0) inside its own namespace.

The flag was written by that process to `/tmp/secret` inside `dojo-userns`.

Your job: **find the user-namespace process, read its uid_map to prove root-in-namespace maps to uid 65534 on the outer system, then retrieve the flag.**

---

## Mission

1. `docker exec` into `dojo-userns`
2. Find the PID of the background process running in a user namespace (hint: `/tmp/userns-pid`)
3. Read `/proc/<pid>/uid_map` — confirm the mapping `0 65534 1`
4. Read the flag from `/tmp/secret`

This is a **discovery** challenge — the flag is in the scenario state. No verify.sh.

---

## Why uid 65534?

Linux reserves uid 65534 for `nobody` — the user with no meaningful permissions. When `unshare --map-root-user` is used without specifying an explicit mapping, it maps:

- uid 0 (root) inside the namespace → uid 65534 (nobody) outside
- gid 0 (root) inside the namespace → gid 65534 (nogroup) outside

This is the convention used by rootless container runtimes (Podman, rootless Docker, containerd with userns). It means a container can "own" its own files, bind its own ports (above 1024), and do most operations — but it has zero privilege on the actual host.

---

## Going Deeper: Subuid and Subgid

For full rootless containers with many users (like a multi-user server), the system uses `/etc/subuid` and `/etc/subgid` to allocate UID ranges:

```
# /etc/subuid
alice:100000:65536
bob:165536:65536
```

This means Alice's user namespace gets UIDs 100000–165535 on the host. Her container's root (uid 0) maps to uid 100000. Her container's uid 1000 maps to uid 101000. No overlap with other users' container UIDs.

The `newuidmap` and `newgidmap` setuid helpers write these mappings into `/proc/<pid>/uid_map` and `/proc/<pid>/gid_map`. Podman calls them automatically.

---

## Exploration Paths

There are two ways to find the flag:

**Path A — Follow the PID file:**
```bash
docker exec dojo-userns cat /tmp/userns-pid
# → <PID>
docker exec dojo-userns cat /proc/<PID>/uid_map
# → 0  65534  1
docker exec dojo-userns cat /tmp/secret
```

**Path B — Grep for user-namespace processes:**
```bash
docker exec dojo-userns bash -c \
  "for pid in /proc/[0-9]*/uid_map; do
     map=\$(cat \$pid 2>/dev/null);
     echo \"\$pid: \$map\";
   done" | grep '65534'
# Shows which process has the user namespace mapping
```

---

## Hardening Preview

The correct production posture for rootless containers:
1. Enable Docker's `userns-remap` mode in `daemon.json`: `{"userns-remap": "default"}`
2. Ensure `/etc/subuid` and `/etc/subgid` have entries for the Docker user
3. For Kubernetes: use the `hostUsers: false` field in the PodSpec (1.25+)

This ensures that even a container escape gives the attacker nothing — they land as `nobody` on the host with zero persistence capability.

---

## Setup

```bash
bash courses/course-37-docker-internals/challenges/16-rootless-userns/setup.sh
```

After setup, the container `dojo-userns` is running with a user-namespace process inside. Enter it and explore.

> **Note:** This challenge requires a privileged container to demonstrate user namespace mechanics on macOS (Docker Desktop). The privileged container acts as the "Linux host" — all uid_map exploration happens inside it.
