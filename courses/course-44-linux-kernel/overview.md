# Linux Kernel for Engineers — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 22-30 h  
> **Prerequisites:** course-37-docker-internals, Kubernetes fundamentals, Linux command line proficiency  
> **Topics:** linux, kernel, namespaces, cgroups, scheduler, ebpf, internals, networking, memory, vfs

---

## About This Course

Make Docker and Kubernetes click at the kernel level. Eight deep-dive modules covering syscalls, the CFS/EEVDF scheduler, all eight namespace types, cgroup v2 resource control, virtual memory and page tables, the VFS and OverlayFS, the full netfilter/iptables packet path, and an eBPF observability primer — plus eight hands-on challenges that run inside a privileged Linux container so macOS learners get the full kernel experience.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Syscall Boundary: Where Your Code Enters the Kernel

In 2017, Cloudflare suffered a data leak where HTTP responses contained fragments of unrelated users' private keys and cookies. The root cause: a bug in `cf-html-parser` corrupted a pointer, and the subsequent memory read crossed into kernel-mapped pages via `/dev/mem`-adjacent paths. Understanding the user/kernel boundary — what is mapped where, what instructions trigger the crossing, and what the kernel enforces — is prerequisite knowledge for debugging any class of memory, security, or performance issue in production Linux systems.

### Module 02: Processes, Threads, and Scheduling: How the Kernel Shares the CPU

In 2019, a Kubernetes node at a large fintech ran 180 pods with a mix of CPU-intensive batch jobs and latency-sensitive API servers. The API server p99 latency was 400ms despite the nodes being at 60% CPU utilization. The root cause: the batch pods were in the same CFS runqueue, their cumulative weight was 90% of total weight, and the API server pods were starved for CPU time for up to 300ms between getting slices. The fix was not "add more nodes" — it was `cpu.weight` on the right cgroup hierarchy. This module explains why that worked.

### Module 03: Namespaces: The Isolation Primitive Beneath Every Container

In 2019, a CVE (CVE-2019-5736) in runc allowed a malicious container to overwrite the host's runc binary by exploiting a race condition in `/proc/self/exe` file descriptor handling during container exec. The fix required understanding how the PID namespace and mount namespace interact — specifically, that a container process's view of `/proc/self/exe` could be made to point to a different inode than the host expected. Without a thorough understanding of namespace semantics, this class of breakout is invisible. This module derives how all eight namespace types work from first principles.

### Module 04: cgroups v2: Resource Control From First Principles

In 2021, a production Kubernetes cluster at a major bank had a memory leak in a Java service that grew to 4GB. The OOM killer triggered and killed a sidecar envoy proxy instead of the leaking Java container — because the envoy had touched fewer pages recently and had a lower `oom_score_adj`. All traffic to that pod dropped until the sidecar restarted. The Java process survived. The engineers had not set `limits.memory` on the Java container, so the OOM killer was operating on the entire pod's memory footprint without the K8s-intended hierarchy. This module explains how to design cgroup hierarchies that make the OOM killer do what you intend.

### Module 05: Module 5: Memory Management

In 2021, a Cloudflare incident caused ~24-hour degraded performance on their edge nodes. Root cause: Transparent Huge Pages (THP) enabled globally caused the kernel to defragment memory (`khugepaged`) at inopportune moments, stalling page faults for 100ms+. The fix was `echo madvise > /sys/kernel/mm/transparent_hugepage/enabled`. Memory management is not abstract theory — it determines whether your pods OOM at 2 AM or not.

### Module 06: Module 6: The VFS and Filesystems

In 2019, a Kubernetes cluster at a large fintech OOM-killed several pods because overlayfs copy-up operations on startup were creating unexpected I/O and memory pressure. Every pod starting from a large base image triggered copy-up for `/etc/hosts`, `/etc/resolv.conf`, and log files — each copy-up reads the full file into page cache attributed to the container's cgroup, then writes to the upper layer. With 50 pods starting simultaneously, the writeback queue saturated. Understanding VFS and overlayfs mechanics is prerequisite for diagnosing container storage pathologies.

### Module 07: Module 7: Networking Stack and Netfilter

In 2022, a production Kubernetes cluster at a payments company intermittently dropped ~0.1% of requests under load. The root cause was conntrack table exhaustion (`nf_conntrack_max` defaulting to 65536) combined with TIME_WAIT connections not expiring fast enough. The fix required `nf_conntrack_max = 1048576`, `net.netfilter.nf_conntrack_tcp_timeout_time_wait = 30`, and switching kube-proxy to IPVS mode. Zero understanding of conntrack made this a 3-day incident. This module traces every packet from NIC interrupt to socket buffer.

### Module 08: Module 8: Observability with eBPF

In 2020, Netflix's performance team published findings on their production Linux hosts showing that ~60% of observed latency spikes were invisible to both APM agents and traditional `perf`/`strace` tooling because they occurred inside the kernel — specifically in scheduler wakeup latency, page fault handling, and TCP retransmit logic. eBPF closed that gap. Falco now detects container escapes in real time using eBPF tracepoints. Cilium replaced 100K+ iptables rules with eBPF maps at scale. This module builds the mental model for all three.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Trace a Syscall | Easy | discovery | 20 min | 25 pts |
| 2 | Build a Container by Hand | Hard | verifier | 60 min | 100 pts |
| 3 | Cgroup OOM Forensics | Medium | discovery | 30 min | 50 pts |
| 4 | Scheduler Starvation | Hard | verifier | 45 min | 100 pts |
| 5 | Mount Propagation Trap | Hard | discovery | 45 min | 100 pts |
| 6 | Netns Veth Wiring | Hard | verifier | 50 min | 100 pts |
| 7 | Page Cache Detective | Medium | discovery | 30 min | 50 pts |
| 8 | eBPF Syscall Counter | Insane | verifier | 60 min | 150 pts |

### Challenge Objectives

**1. Trace a Syscall:** Use strace to discover which secret file path a mystery binary tries to open — the path name contains the flag.
**2. Build a Container by Hand:** Using only unshare, mount, pivot_root, and cgroup v2 — build an isolated process with its own mnt+pid+net+uts namespaces and a cpu cgroup limit.
**3. Cgroup OOM Forensics:** Inspect cgroup v2 memory files and PSI stall data to diagnose an OOM situation — the flag is hidden where PSI evidence is stored.
**4. Scheduler Starvation:** Fix cpu.weight and cpu.max so a starving cgroup gets its fair share of CPU time — verify.sh checks the ratio.
**5. Mount Propagation Trap:** Diagnose why a bind mount isn't visible in a child mount namespace — read /proc/self/mountinfo to find the propagation mode — the flag is on the shared mount.
**6. Netns Veth Wiring:** Wire two network namespaces together with a veth pair, assign IPs, and make them ping — the primitive behind every CNI plugin.
**7. Page Cache Detective:** Distinguish application RSS from page cache using /proc/meminfo and smaps — the flag is hidden where the true RSS is documented.
**8. eBPF Syscall Counter:** Write a bpftrace script that counts execve syscalls per comm over 10 seconds and emits results — verify.sh validates against a known workload.

---

## Suggested Learning Order

```
Module 1: The Syscall Boundary: Where Your Code Enters the Kernel
  ↓
Module 2: Processes, Threads, and Scheduling: How the Kernel Shares the CPU
  ↓
Module 3: Namespaces: The Isolation Primitive Beneath Every Container
  ↓
Module 4: cgroups v2: Resource Control From First Principles
  ↓
Module 5: Module 5: Memory Management
  ↓
Module 6: Module 6: The VFS and Filesystems
  ↓
Module 7: Module 7: Networking Stack and Netfilter
  ↓
Module 8: Module 8: Observability with eBPF
  ↓
Challenge 1: Trace a Syscall
  ↓
Challenge 2: Build a Container by Hand
  ↓
Challenge 3: Cgroup OOM Forensics
  ↓
Challenge 4: Scheduler Starvation
  ↓
Challenge 5: Mount Propagation Trap
  ↓
Challenge 6: Netns Veth Wiring
  ↓
Challenge 7: Page Cache Detective
  ↓
Challenge 8: eBPF Syscall Counter
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
