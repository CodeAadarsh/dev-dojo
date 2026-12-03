# Red Team / Blue Team: Cloud-Native Security Mastery — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 25–35 h  
> **Prerequisites:** Courses 01, 03, 30, 37, Linux internals (namespaces, capabilities), K8s RBAC and admission controllers, Comfort reading and writing YAML, Bash, Go  
> **Topics:** security, red-team, blue-team, falco, vault, spiffe, opa, kyverno, devsecops, supply-chain, incident-response, cloud-iam, mitre-attack

---

## About This Course

Full kill chain, full defense. Attack a Kubernetes cluster using the MITRE ATT&CK framework — IMDS credential theft, lateral movement, container escape, data exfiltration — then flip to blue team: Falco runtime detection, SPIFFE/SPIRE zero trust, Vault dynamic secrets, OPA/Kyverno policy, CIS hardening, and incident response. Ends with a Red Team Lab: a deliberately misconfigured cluster you attack end-to-end then harden from scratch.

---

## Modules

This course has **12 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: MITRE ATT&CK for Containers — The Full Kill Chain

> **Module 01 · Course 38** — Before you can defend a Kubernetes cluster, you need to think like the attacker. This module gives you the attacker's mental model: a systematic framework called MITRE ATT&CK that maps every step of a real cloud-native intrusion from "scanning the internet" to "data stolen, cluster owned."

### Module 02: Reconnaissance & Initial Access — Getting Your First Foothold

> **Module 02 · Course 38** — The attacker's first question is always: *"What can I reach, and what does it tell me?"* Reconnaissance is systematic — not random clicking. This module teaches both sides: how attackers map the K8s attack surface from outside and inside, and what defenders see when it's happening.

### Module 03: Execution, Privilege Escalation & Persistence

> **Module 03 · Course 38** — You have a container shell. Now what? This module covers the techniques attackers use to turn that limited container shell into full node access, install persistence that survives restarts, and leave backdoors that live through credential rotation.

### Module 04: Lateral Movement & Data Exfiltration

> **Module 04 · Course 38** — You have one pod. The valuable data is in another namespace. This module covers how attackers move through a Kubernetes cluster after their initial foothold — and the two channels they use to get data out.

### Module 05: Cloud IAM & Metadata Service Attacks — Stealing the Node's Cloud Credentials

> **Module 05 · Course 38** — Your pod is in a Kubernetes cluster running on AWS, GCP, or Azure. The node it runs on has an IAM role attached. That role lets the node call cloud APIs. And there's a special IP address — `169.254.169.254` — that any process on the node (including your pod) can reach to get those cloud credentials. No authentication required. This module covers how attackers exploit the Instance Metadata Service, what real-world permissions are at stake, and how to shut it down.

### Module 06: Runtime Detection with Falco — Catching Attackers in the Act

> **Module 06 · Course 38** — The attacker is inside your cluster. They exploited a vulnerability, got a pod shell, and are running commands. Every one of those commands is a system call. `execve()` to run a binary. `open()` to read a file. `connect()` to reach out over the network. Falco sits at the kernel level and watches every syscall every container makes. When the pattern matches a known attack technique, it fires an alert. This is runtime security — not static analysis, not image scanning, but live detection of attacker behavior as it happens.

### Module 07: Zero Trust with SPIFFE/SPIRE — Cryptographic Workload Identity

> **Module 07 · Course 38** — "Trust the network" is the old model. Zero Trust says: trust nothing by default, verify everything cryptographically. This module covers SPIFFE (the standard), SPIRE (the implementation), and how they replace IP-based trust with short-lived X.509 certificates that prove workload identity.

### Module 08: Secrets Management with Vault

> **Module 08 · Course 38** — Secrets in Kubernetes Secrets are base64-encoded, not encrypted, and readable by anyone with `get secret` RBAC. HashiCorp Vault is the production-grade secrets manager: dynamic credentials, automatic rotation, full audit trail, and multiple auth backends. This module covers every Vault pattern you'll encounter in K8s.

### Module 09: DevSecOps Pipeline Security — Securing the Code-to-Cluster Path

> **Module 09 · Course 38** — Attackers have figured out that the deployment pipeline is often the weakest link. It has cluster access, cloud credentials, and runs arbitrary code from pull requests. This module covers every attack vector from expression injection in GitHub Actions to stolen build secrets, and the controls that stop them.

### Module 10: Policy as Code — OPA Gatekeeper and Kyverno

> **Module 10 · Course 38** — The scanner found a critical CVE. The developer committed a privileged container. The intern deployed an image with no resource limits. All three made it to production because nothing at the cluster level said "no." Policy as Code means you define your security rules in code, version-control them, and have the cluster enforce them automatically — on every single `kubectl apply`, forever. OPA Gatekeeper and Kyverno are the two main systems that do this. This module covers both.

### Module 11: CIS Hardening and Incident Response — Locking Down and Fighting Back

> **Module 11 · Course 38** — Policies block known attacks. Falco detects unknown behavior. But what about everything that slipped through before you deployed those controls? And what about the cluster configuration itself — the API server flags, the etcd settings, the audit log policy that nobody turned on? This module covers CIS Kubernetes Benchmarks (the gold standard for cluster hardening) and the full Incident Response playbook for when something has already gone wrong.

### Module 12: The Red Team Lab — Full Kill Chain, Full Hardening

> **Module 12 · Course 38** — Everything in this course has been building to this moment. This module walks you through a deliberately misconfigured Kubernetes cluster: first as the attacker who finds and exploits every weakness, then as the defender who patches each hole. By the end, you will have personally executed a full kill chain AND built the complete hardening stack that stops it. This is what security mastery looks like.

---

## Challenges

This course has **15 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | IMDS Credential Theft | Medium | discovery | 35 min | 50 pts |
| 2 | Audit Log Forensics | Medium | discovery | 35 min | 50 pts |
| 3 | Falco Tripwire | Medium | verifier | 40 min | 50 pts |
| 4 | OPA Policy Escape | Hard | verifier | 50 min | 100 pts |
| 5 | CI/CD Injection | Hard | verifier | 50 min | 100 pts |
| 6 | Vault Dynamic Credentials | Hard | verifier | 55 min | 100 pts |
| 7 | SPIFFE Workload Attestation | Hard | verifier | 55 min | 100 pts |
| 8 | kube-bench CIS Hardening | Hard | verifier | 60 min | 100 pts |
| 9 | Runtime Evasion | Insane | discovery | 75 min | 200 pts |
| 10 | Lateral Movement Chain | Insane | discovery | 75 min | 200 pts |
| 11 | Supply Chain Inject | Insane | verifier | 80 min | 200 pts |
| 12 | Admission Gauntlet | Hard | verifier | 60 min | 100 pts |
| 13 | mTLS Intercept | Hard | verifier | 55 min | 100 pts |
| 14 | Incident Playbook | Insane | verifier | 90 min | 200 pts |
| 15 | Red Team Lab Boss | Insane | verifier | 120 min | 300 pts |

### Challenge Objectives

**1. IMDS Credential Theft:** Steal cloud IAM credentials from the Instance Metadata Service (169.254.169.254) from inside a running pod.
**2. Audit Log Forensics:** An attacker already compromised the cluster. Find what they did and where they hid the flag — it's buried in the Kubernetes audit log trail.
**3. Falco Tripwire:** Trigger 3 specific Falco rules as the attacker — then write the custom rule that would have caught you even earlier.
**4. OPA Policy Escape:** Bypass a deliberately weak OPA ConstraintTemplate to deploy a privileged pod — then write the corrected constraint that blocks it.
**5. CI/CD Injection:** Exploit a GitHub Actions expression injection vulnerability to exfiltrate a secret — then patch the workflow to prevent it.
**6. Vault Dynamic Credentials:** Replace a hardcoded database password with Vault dynamic secrets — prove the lease expires and a new credential is issued automatically.
**7. SPIFFE Workload Attestation:** Configure SPIRE to issue an SVID to a workload pod — prove the cryptographic identity was attested and the SVID was delivered.
**8. kube-bench CIS Hardening:** Run kube-bench CIS Level 1 on the control plane — fix every FAIL item until the benchmark passes.
**9. Runtime Evasion:** Achieve a container escape while evading all default Falco rules — no alert must fire in the Falco log while you retrieve the flag.
**10. Lateral Movement Chain:** Three-hop attack: compromise pod A → steal its ServiceAccount token → pivot to namespace B → steal node kubeconfig → retrieve the final flag.
**11. Supply Chain Inject:** A malicious package was injected into the dependency tree. Detect it via SBOM diff, patch the dependency, re-sign, and prove admission blocks the unsigned image.
**12. Admission Gauntlet:** Five attack patterns will be attempted against your cluster — write OPA + Kyverno policies that block all five. The verifier runs the attacks and checks each is rejected.
**13. mTLS Intercept:** Intercept plaintext service-to-service traffic as a rogue pod — then enforce mTLS so the same intercept becomes impossible.
**14. Incident Playbook:** An attack is active in the cluster right now. Detect it via Falco + audit logs, trace the blast radius, isolate the compromised workload, and rotate all affected credentials.
**15. Red Team Lab Boss:** The boss: attack the vulnerable lab cluster through the full kill chain (5 attack flags), then harden it completely (5 hardening verifications). Both must pass.

---

## Suggested Learning Order

```
Module 1: MITRE ATT&CK for Containers — The Full Kill Chain
  ↓
Module 2: Reconnaissance & Initial Access — Getting Your First Foothold
  ↓
Module 3: Execution, Privilege Escalation & Persistence
  ↓
Module 4: Lateral Movement & Data Exfiltration
  ↓
Module 5: Cloud IAM & Metadata Service Attacks — Stealing the Node's Cloud Credentials
  ↓
Module 6: Runtime Detection with Falco — Catching Attackers in the Act
  ↓
Module 7: Zero Trust with SPIFFE/SPIRE — Cryptographic Workload Identity
  ↓
Module 8: Secrets Management with Vault
  ↓
Module 9: DevSecOps Pipeline Security — Securing the Code-to-Cluster Path
  ↓
Module 10: Policy as Code — OPA Gatekeeper and Kyverno
  ↓
Module 11: CIS Hardening and Incident Response — Locking Down and Fighting Back
  ↓
Module 12: The Red Team Lab — Full Kill Chain, Full Hardening
  ↓
Challenge 1: IMDS Credential Theft
  ↓
Challenge 2: Audit Log Forensics
  ↓
Challenge 3: Falco Tripwire
  ↓
Challenge 4: OPA Policy Escape
  ↓
Challenge 5: CI/CD Injection
  ↓
Challenge 6: Vault Dynamic Credentials
  ↓
Challenge 7: SPIFFE Workload Attestation
  ↓
Challenge 8: kube-bench CIS Hardening
  ↓
Challenge 9: Runtime Evasion
  ↓
Challenge 10: Lateral Movement Chain
  ↓
Challenge 11: Supply Chain Inject
  ↓
Challenge 12: Admission Gauntlet
  ↓
Challenge 13: mTLS Intercept
  ↓
Challenge 14: Incident Playbook
  ↓
Challenge 15: Red Team Lab Boss
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
