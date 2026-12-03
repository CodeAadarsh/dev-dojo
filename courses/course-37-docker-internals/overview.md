# Docker Internals & Mastery — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 20–25 h  
> **Prerequisites:** Basic Dockerfiles, Linux command line, course-01 Module 02 recommended  
> **Topics:** docker, containers, linux, internals, registry, security

---

## About This Course

Go from Docker user to Docker understander. Linux namespaces, cgroups, OverlayFS, Dockerfile mastery, networking internals, container security, building a container runtime from scratch, and running your own private registry — 11 modules and 15 hands-on challenges.

---

## Modules

This course has **11 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: How Docker Actually Works

> **Module 01 · Course 37** — You've been using Docker for a while. You know `docker build`, `docker run`, `docker push`. But what actually happens when you type those commands? Who does the work? This module tears open the black box and shows you every component in the chain — so the next time something breaks, you know exactly where to look.

### Module 02: Linux Namespaces — The Walls That Make a Container

> **Module 02 · Course 37** — A container isn't magic. It's a regular Linux process with a restricted view of the world. The kernel uses **namespaces** to give it that restricted view — each namespace hides a different part of the system. This module shows you all eight, what each one isolates, and how to poke at them from both sides.

### Module 03: cgroups — How the Kernel Enforces Resource Limits

> **Module 03 · Course 37** — Namespaces give containers isolation. But what stops one container from using 100% of your CPU or eating all your memory? That's cgroups. If namespaces are the **walls**, cgroups are the **budget**. This module shows you how Docker translates `--cpus 0.5 --memory 128m` into actual kernel-enforced limits — and how to read and verify them live.

### Module 04: OverlayFS — What's Actually on Disk

> **Module 04 · Course 37** — Every time you `docker pull nginx`, Docker downloads layers and stores them on disk. Every time you start a container, it gets a filesystem that looks like a complete Linux system — but it's not a copy. This module shows you how OverlayFS stacks read-only layers into one unified view, gives each container a thin writable layer on top, and why `rm bigfile` in a later RUN doesn't actually save space.

### Module 05: Dockerfile Mastery — Beyond the Basics

> **Module 05 · Course 37** — You already know cache ordering and multi-stage builds from the K8s course. This module goes deeper on the instructions that trip up experienced developers: ARG vs ENV, shell form vs exec form (and why it breaks `docker stop`), BuildKit secrets, cache mounts, and `.dockerignore`. Each section explains the WHY before the HOW.

### Module 06: Multi-Stage Builds and Minimal Images

> **Module 06 · Course 37** — A Go app needs a 1 GB compiler to build but only a 5 MB binary to run. A Java app needs a 500 MB JDK to compile but just a 200 MB JRE to execute. Multi-stage builds let you use a fat environment to build and ship only the output. This module shows you how to do it right, which base images to choose, and how to verify the result.

### Module 07: Docker Networking — Packets and Plumbing

> **Module 07 · Course 37** — When your container pings google.com, what actually happens? The packet doesn't just teleport — it goes through a virtual Ethernet cable, a Linux bridge, an iptables NAT rule, and your physical NIC. This module traces every hop, shows you the iptables rules Docker injects, and explains why containers on different custom networks can't talk to each other.

### Module 08: Volumes and Storage — Where Data Lives

> **Module 08 · Course 37** — A container's filesystem is ephemeral. The writable layer (upperdir from OverlayFS) is deleted the moment `docker rm` runs. If your app wrote a file there, it's gone. This module explains the three types of persistent storage Docker supports, where each one lives on the host, and how to choose between them.

### Module 09: Container Security — What Stops a Container Escaping

> **Module 09 · Course 37** — A container is not a VM. The kernel is shared. What actually stops a rogue container from becoming root on the host? The answer is several layers: Linux capabilities, seccomp syscall filtering, AppArmor/SELinux policies, and user namespaces. This module explains each one, shows you how Docker uses them, and shows you what `--privileged` turns off.

### Module 10: Build a Container Runtime from Scratch

> **Module 10 · Course 37** — This is the most hands-on module in the course. We're going to create a running "container" using nothing but Linux kernel primitives — no Docker, no containerd, no runc. Just bash, `unshare`, `pivot_root`, and writes to `/sys/fs/cgroup`. By the end, you'll understand exactly what runc does on every `docker run`, and you'll never look at a container the same way again.

### Module 11: Run Your Own Docker Registry

> **Module 11 · Course 37** — Every `docker push` and `docker pull` talks to a registry. Docker Hub, GHCR, ECR — they all implement the same open standard: the OCI Distribution Specification. This module shows you exactly how that protocol works, runs a production-capable registry with authentication, connects it to a kind cluster, and covers Harbor for teams who need more. This is the boss module.

---

## Challenges

This course has **21 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Fat Image Diet | Easy | discovery | 20 min | 20 pts |
| 2 | Cache Busted | Easy | verifier | 25 min | 20 pts |
| 3 | Entrypoint Trap | Easy | verifier | 20 min | 20 pts |
| 4 | Multi-Stage Go Build | Medium | verifier | 35 min | 50 pts |
| 5 | Cross-Platform Build | Medium | verifier | 30 min | 50 pts |
| 6 | Namespace Spelunker | Medium | discovery | 30 min | 50 pts |
| 7 | Cgroup Enforcer | Medium | verifier | 30 min | 50 pts |
| 8 | Network Detective | Medium | verifier | 40 min | 50 pts |
| 9 | Volume Leakage | Easy | verifier | 20 min | 25 pts |
| 10 | Security Lockdown | Medium | verifier | 30 min | 50 pts |
| 11 | Distroless Debug | Hard | verifier | 45 min | 100 pts |
| 12 | Bare Metal Container | Hard | discovery | 60 min | 100 pts |
| 13 | Image Signing | Hard | verifier | 45 min | 100 pts |
| 14 | Custom Bridge Isolation | Hard | verifier | 45 min | 100 pts |
| 15 | Registry Boss | Insane | verifier | 90 min | 200 pts |
| 16 | Rootless Userns | Hard | discovery | 45 min | 100 pts |
| 17 | BuildKit SBOM Attestation | Hard | verifier | 45 min | 100 pts |
| 18 | Runc From Scratch | Insane | verifier | 60 min | 150 pts |
| 19 | Image Layer Forensics | Medium | discovery | 25 min | 50 pts |
| 20 | Dirty Layer Cache Poison | Hard | discovery | 40 min | 100 pts |
| 21 | Seccomp Profile Craft | Hard | verifier | 45 min | 100 pts |

### Challenge Objectives

**1. Fat Image Diet:** Find the flag hidden in the labels of a bloated Docker image by diagnosing which layer is wasting space.
**2. Cache Busted:** Fix a Dockerfile where every build reinstalls all dependencies from scratch — wrong layer order is the culprit.
**3. Entrypoint Trap:** A pod exits instantly — wrong ENTRYPOINT/CMD combination. Fix it so the container stays Running.
**4. Multi-Stage Go Build:** Build a Go binary in a build stage and ship only the binary on a distroless base — final image must be under 20 MB.
**5. Cross-Platform Build:** A pod fails with exec format error — the image was built for the wrong CPU architecture. Rebuild it for the correct platform.
**6. Namespace Spelunker:** Enter a running container's mount namespace using only nsenter — no docker exec allowed — and retrieve the hidden flag.
**7. Cgroup Enforcer:** A pod has no resource limits — a production disaster waiting to happen. Add limits and verify via the cgroup filesystem.
**8. Network Detective:** Two pods cannot communicate — diagnose which network rule is blocking them and fix the network configuration.
**9. Volume Leakage:** An app loses its data every time the pod restarts — it's writing to the container layer. Fix it with a proper Volume mount.
**10. Security Lockdown:** Harden a pod running as root with all capabilities — apply non-root, read-only filesystem, drop all caps, and seccomp.
**11. Distroless Debug:** A distroless container is crashlooping — no shell inside. Use kubectl debug ephemeral containers to diagnose and fix it.
**12. Bare Metal Container:** Create a running container using ONLY Linux primitives — unshare, pivot_root, and cgroups. No Docker, no containerd.
**13. Image Signing:** Sign a container image with cosign and push the signature to the registry — proving the image hasn't been tampered with.
**14. Custom Bridge Isolation:** Create an isolated custom Docker bridge network, prove containers on it can reach each other but NOT the default bridge.
**15. Registry Boss:** Deploy a private Docker registry with auth in-cluster, push an image to it, and prove a Pod can pull from your registry.
**16. Rootless Userns:** Prove that 'root' inside a user namespace maps to an unprivileged host UID — and retrieve the flag hidden by that mapping.
**17. BuildKit SBOM Attestation:** Build an image with BuildKit's SBOM and provenance attestations, then prove the attestation is attached by inspecting the OCI index.
**18. Runc From Scratch:** Drive runc directly — no dockerd, no containerd — to run a container from a hand-crafted OCI bundle, then prove it ran by reading runc state.
**19. Image Layer Forensics:** A secret was committed in an early image layer then deleted. It still lives in the layer blob — extract it.
**20. Dirty Layer Cache Poison:** A multi-stage build leaks a build-time ARG into the final image. Find where it survives using docker history and layer inspection.
**21. Seccomp Profile Craft:** Write a custom seccomp profile that blocks the unshare syscall (EPERM) while keeping the container functional, then run with --security-opt seccomp=profile.json.

---

## Suggested Learning Order

```
Module 1: How Docker Actually Works
  ↓
Module 2: Linux Namespaces — The Walls That Make a Container
  ↓
Module 3: cgroups — How the Kernel Enforces Resource Limits
  ↓
Module 4: OverlayFS — What's Actually on Disk
  ↓
Module 5: Dockerfile Mastery — Beyond the Basics
  ↓
Module 6: Multi-Stage Builds and Minimal Images
  ↓
Module 7: Docker Networking — Packets and Plumbing
  ↓
Module 8: Volumes and Storage — Where Data Lives
  ↓
Module 9: Container Security — What Stops a Container Escaping
  ↓
Module 10: Build a Container Runtime from Scratch
  ↓
Module 11: Run Your Own Docker Registry
  ↓
Challenge 1: Fat Image Diet
  ↓
Challenge 2: Cache Busted
  ↓
Challenge 3: Entrypoint Trap
  ↓
Challenge 4: Multi-Stage Go Build
  ↓
Challenge 5: Cross-Platform Build
  ↓
Challenge 6: Namespace Spelunker
  ↓
Challenge 7: Cgroup Enforcer
  ↓
Challenge 8: Network Detective
  ↓
Challenge 9: Volume Leakage
  ↓
Challenge 10: Security Lockdown
  ↓
Challenge 11: Distroless Debug
  ↓
Challenge 12: Bare Metal Container
  ↓
Challenge 13: Image Signing
  ↓
Challenge 14: Custom Bridge Isolation
  ↓
Challenge 15: Registry Boss
  ↓
Challenge 16: Rootless Userns
  ↓
Challenge 17: BuildKit SBOM Attestation
  ↓
Challenge 18: Runc From Scratch
  ↓
Challenge 19: Image Layer Forensics
  ↓
Challenge 20: Dirty Layer Cache Poison
  ↓
Challenge 21: Seccomp Profile Craft
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
