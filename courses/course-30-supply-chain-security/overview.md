# Supply-Chain Security — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 14–20 h  
> **Prerequisites:** Courses 1 & 3 (security), Docker + kind, Optional: trivy / syft / cosign / Kyverno for specific challenges  
> **Topics:** supply-chain, slsa, sbom, cosign, sigstore, trivy, admission

---

## About This Course

Secure the path from code to cluster: dependency & lockfile integrity, SBOMs (SPDX/CycloneDX, syft), vulnerability scanning (trivy/grype, CVE triage), image signing & verification (cosign/sigstore keyless, Rekor), provenance & SLSA levels, and admission enforcement that only lets signed, scanned images run — each a hands-on exercise verifying the artifact or policy you produce.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Supply-Chain Threat Model

> **Module 01 · Course 30** — SolarWinds compromised 18,000 organizations through a build step. The xz-utils backdoor lived in an open-source dependency for two years before being caught by accident. Neither attack exploited a runtime vulnerability: the supply chain *was* the attack surface. This module maps where those attacks enter, how defenders frame them systematically, and how to locate your own chain's weakest link before an adversary does.

### Module 02: Dependency Security

> **Module 02 · Course 30** — The top 1,000 npm packages have an average of 683 transitive dependencies. Your `package.json` says `"express": "^4.18.0"` and you think you're depending on one package. You're not. This module is about owning that entire graph: locking it, hashing it, auditing it, and automating the parts that atrophy without automation.

### Module 03: SBOMs

> **Module 03 · Course 30** — A Software Bill of Materials is a structured, machine-readable manifest of every component in a piece of software. If you can't enumerate what's running, you can't know when something is vulnerable. This module is about generating SBOMs, reading them fluently, and plugging them into vulnerability and license workflows.

### Module 04: Vulnerability Scanning

> **Module 04 · Course 30** — A scanner found 300 CVEs in your image. 211 of them are from the base OS's libc and can't be fixed without upgrading the base image. 62 have no fix available at all. 4 are Critical with CVSS 9.8 and patches available right now. The hard part isn't running the scanner — it's knowing which of those numbers to act on, and how to stop 296 noisy findings from burying the 4 that matter.

### Module 05: Signing & Provenance

> **Module 05 · Course 30** — A container image is just a tarball. A tag is a mutable pointer. Neither proves *who* built the image, *when*, or *from what source*. Signing and provenance close that gap — and once you understand the threat model, you'll see why "it came from our registry" is not a safety guarantee.

### Module 06: Admission Enforcement

> **Module 06 · Course 30** — Signing images proves provenance. Admission enforcement makes that proof *mandatory*. Without it, signing is a paper audit trail — a developer can always `kubectl run` an unsigned image and nothing stops it. Admission webhooks are the last gate between the API server and a running workload.

### Module 07: Securing the Build & CI

> **Module 07 · Course 30** — Every control in modules 01–06 defends the *output* of your build. This module defends the *build itself*. A hermetic, ephemeral, least-privilege CI pipeline is the difference between a supply-chain attack that stops at your registry and one that starts inside it.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Pin and Verify Dependencies | Medium | verifier | 30 min | 20 pts |
| 2 | Generate an SBOM | Medium | verifier | 25 min | 20 pts |
| 3 | Scan and Fix Vulnerabilities | Hard | verifier | 35 min | 25 pts |
| 4 | Sign and Verify Artifacts with cosign | Hard | verifier | 30 min | 25 pts |
| 5 | Require Signed Images with Kyverno | Hard | verifier | 45 min | 30 pts |
| 6 | Generate a SLSA Provenance Attestation | Hard | verifier | 40 min | 25 pts |

### Challenge Objectives

**1. Pin and Verify Dependencies:** Implement a checker that detects unpinned deps and tampered package hashes, then pin the offending dep in requirements.in.
**2. Generate an SBOM:** Implement a CycloneDX 1.4 SBOM generator in Python that produces a valid components list with purls, then write the SBOM to disk.
**3. Scan and Fix Vulnerabilities:** Implement a dependency vulnerability scanner that matches deps against an advisory DB, then bump the flagged dep to its fixed version.
**4. Sign and Verify Artifacts with cosign:** Generate a cosign key pair, sign a build artifact, verify the signature holds—and prove that a tampered copy is rejected.
**5. Require Signed Images with Kyverno:** Author a Kyverno ClusterPolicy in Enforce mode that uses verifyImages rules to block unsigned images from running in the dojo-supplychain namespace.
**6. Generate a SLSA Provenance Attestation:** Implement generate_attestation.py to produce a valid in-toto Statement v0.1 with a SLSA Provenance v0.2 predicate, and check_attestation.py to verify—and reject tampered or incomplete attestations.

---

## Suggested Learning Order

```
Module 1: The Supply-Chain Threat Model
  ↓
Module 2: Dependency Security
  ↓
Module 3: SBOMs
  ↓
Module 4: Vulnerability Scanning
  ↓
Module 5: Signing & Provenance
  ↓
Module 6: Admission Enforcement
  ↓
Module 7: Securing the Build & CI
  ↓
Challenge 1: Pin and Verify Dependencies
  ↓
Challenge 2: Generate an SBOM
  ↓
Challenge 3: Scan and Fix Vulnerabilities
  ↓
Challenge 4: Sign and Verify Artifacts with cosign
  ↓
Challenge 5: Require Signed Images with Kyverno
  ↓
Challenge 6: Generate a SLSA Provenance Attestation
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
