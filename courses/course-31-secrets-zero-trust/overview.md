# Secrets & Zero Trust — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 14–20 h  
> **Prerequisites:** Courses 1 & 16 (auth), Docker + kind, Optional: Vault / External Secrets Operator / sealed-secrets  
> **Topics:** secrets, vault, zero-trust, external-secrets, mtls, spiffe

---

## About This Course

Stop shipping secrets in plaintext and trust nothing by default: secret managers (HashiCorp Vault — static & dynamic secrets, leases, rotation), External Secrets Operator & sealed-secrets on Kubernetes, encryption at rest & envelope encryption (DEK/KEK/KMS), workload identity & mTLS (SPIFFE/SPIRE), and zero-trust network posture — each a runnable exercise against a local Vault / kind, or pure-Python crypto.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The Secrets Problem

> **Module 01 · Course 31** — Before you touch Vault or External Secrets Operator, you need a precise mental model of *why* the current state is broken. This module maps every failure mode: where secrets leak, why rotation is hard, and what "blast radius" actually means in a production incident.

### Module 02: Secret Managers & Vault

> **Module 02 · Course 31** — A secret manager is not just a fancier place to store base64. It is an *access broker*: it authenticates the caller, checks a policy, issues a short-lived credential, and keeps an immutable audit trail. This module goes deep on HashiCorp Vault — the model that every other manager (AWS Secrets Manager, GCP Secret Manager, Azure Key Vault) was built to resemble.

### Module 03: Secrets on Kubernetes

> **Module 03 · Course 31** — A Kubernetes Secret is not a secrets manager. It is a base64-encoded ConfigMap with an RBAC namespace and a different API group. This module maps the weaknesses precisely, then shows the three serious alternatives: External Secrets Operator (pull from any external store), sealed-secrets (asymmetric encrypt-in-repo), and CSI Secrets Store (mount as files from Vault/AWS/GCP). Each one solves a different part of the problem.

### Module 04: Encryption: At Rest, In Transit & Envelope

> **Module 04 · Course 31** — Most engineers can say "we use AES-256 and TLS." Few can explain why using the same key for a billion records is dangerous, what a nonce is and what happens when it repeats, or why rotating a KMS key doesn't re-encrypt your data. This module fills those gaps: the primitives, envelope encryption (the actual architecture used by every cloud KMS), TLS from the certificate down to the handshake, and the failure modes that cause real breaches.

### Module 05: Workload Identity & mTLS

> **Module 05 · Course 31** — Passwords for services are as broken as passwords for humans. A credential stored in a Secret is a secret that can be copied, exfiltrated, or forgotten in a git history. This module dismantles the long-lived-cred model and replaces it with identity: a workload proves *what it is* using a cryptographic assertion that expires in minutes, not years.

### Module 06: Zero-Trust Networking

> **Module 06 · Course 31** — "The network is trusted" is an assumption that makes every other security control weaker. This module replaces IP-location trust with identity-based authorization and shows you how to apply it incrementally — from Kubernetes NetworkPolicy through service-mesh mTLS and authz policies, all the way to the BeyondCorp model.

### Module 07: Operational Secrets Hygiene

> **Module 07 · Course 31** — Knowing how to store secrets well is half the problem. The other half is operating them over time: rotating them before they're stale, detecting when they've already escaped, leaving an audit trail that makes the post-mortem possible, and knowing exactly what to do in the first 15 minutes after a breach.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Envelope Encryption | Hard | verifier | 45 min | 25 pts |
| 2 | Dynamic Secrets Rotation | Hard | verifier | 40 min | 25 pts |
| 3 | Mutual TLS in Python | Hard | verifier | 60 min | 30 pts |
| 4 | Vault: Read a Secret Under a Scoped Policy | Hard | verifier | 40 min | 25 pts |
| 5 | External Secrets Operator: Declare a Sync | Hard | verifier | 45 min | 30 pts |
| 6 | Sealed Secrets: Commit a Secret Safely | Hard | verifier | 35 min | 25 pts |

### Challenge Objectives

**1. Envelope Encryption:** Implement envelope encryption: generate a DEK, encrypt data with AES-GCM, wrap the DEK with a KEK, and support KEK rotation without re-encrypting the data.
**2. Dynamic Secrets Rotation:** Implement a lease-based dynamic credential backend: issue short-TTL credentials, auto-expire them, revoke on demand, and rotate without leaving two valid credentials in flight.
**3. Mutual TLS in Python:** Build mutual TLS from scratch: create a CA, sign server and client certs, configure server-side client-cert verification, and prove that an unknown client cert or no cert is rejected.
**4. Vault: Read a Secret Under a Scoped Policy:** Write a secret to Vault KV v2, author a policy that allows reading only that path, bind a token to that policy, and prove the token is denied on every other path.
**5. External Secrets Operator: Declare a Sync:** Author a SecretStore and an ExternalSecret in namespace dojo-secrets so the External Secrets Operator would sync a backend secret into a native Kubernetes Secret.
**6. Sealed Secrets: Commit a Secret Safely:** Seal a plaintext Kubernetes Secret with kubeseal so it can safely live in Git, apply the SealedSecret CR, and confirm the controller unseals it into a real Secret in namespace dojo-sealed.

---

## Suggested Learning Order

```
Module 1: The Secrets Problem
  ↓
Module 2: Secret Managers & Vault
  ↓
Module 3: Secrets on Kubernetes
  ↓
Module 4: Encryption: At Rest, In Transit & Envelope
  ↓
Module 5: Workload Identity & mTLS
  ↓
Module 6: Zero-Trust Networking
  ↓
Module 7: Operational Secrets Hygiene
  ↓
Challenge 1: Envelope Encryption
  ↓
Challenge 2: Dynamic Secrets Rotation
  ↓
Challenge 3: Mutual TLS in Python
  ↓
Challenge 4: Vault: Read a Secret Under a Scoped Policy
  ↓
Challenge 5: External Secrets Operator: Declare a Sync
  ↓
Challenge 6: Sealed Secrets: Commit a Secret Safely
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
