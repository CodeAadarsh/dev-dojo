# HashiCorp Vault & Secrets at Scale — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Courses 01, 04, 38, Kubernetes RBAC and ServiceAccounts, Basic TLS / PKI concepts, Comfort running kubectl and reading YAML  
> **Topics:** vault, secrets, pki, kubernetes, security, dynamic-creds, transit, raft, agent-injector

---

## About This Course

Production-grade secrets management on Kubernetes using HashiCorp Vault 1.16. Covers Vault internals (storage backends, barrier seal, Shamir secret sharing, audit devices), every auth method used in real K8s clusters (Kubernetes auth, AppRole, JWT/OIDC), all major secrets engines (KV v2 with versioning, database dynamic credentials, PKI intermediate CA, Transit encryption-as-a-service), and three injection patterns (Vault Agent Injector sidecar, Vault Secrets Operator, External Secrets Operator). Ends with Raft HA, snapshot/restore, and DR replication concepts. Eight K8s-based challenges run Vault 1.16.1 in kind and cover the full lifecycle from first auth config to Raft cluster restore.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Vault Architecture: Storage Backends, Seal, and the Request Pipeline

> **Module 01 · Course 57** — Before configuring a single secrets engine, you need to understand what happens inside Vault when a request arrives, why the barrier matters, and how Raft keeps every byte durable. These internals determine your HA model, your incident-response playbook, and what "encrypted at rest" actually means.

### Module 02: Auth Methods: Kubernetes, AppRole, AWS IAM, JWT/OIDC

> **Module 02 · Course 57** — An auth method is how a client proves its identity to Vault and obtains a token. The token's policies determine what that client can read or write. This module covers every auth method deployed in real Kubernetes clusters, with the token lifecycle that keeps credentials short-lived and auto-renewing.

### Module 03: Secrets Engines: KV v2, Database, PKI, Transit

> **Module 03 · Course 57** — Secrets engines are the plugins that generate, store, or transform secrets. Each engine is mounted at a path; every read or write to that path goes through the engine. This module covers the four engines that account for 90% of real Vault usage, with a focus on operational detail that documentation rarely covers.

### Module 04: PKI Certificates: Intermediate CA, Roles, TTL, Revocation, cert-manager

> **Module 04 · Course 57** — The PKI secrets engine replaces a manual CA + certificate workflow with an API. The hardest part is not the CLI commands — it's understanding why a two-tier CA structure is necessary, how TTL strategy eliminates rotation toil, and how to wire everything to cert-manager so pods get TLS without humans in the loop.

### Module 05: Dynamic Secrets: Database Engine, Lease Management, Revocation, Rotation

> **Module 05 · Course 57** — Dynamic secrets are the defining capability of Vault. The database engine creates unique database users on demand, issues them to exactly one requestor, and drops them when the lease expires. This module covers the full lifecycle: configuration, credential request, lease renewal, pod-termination revocation, and rotation strategy.

### Module 06: Kubernetes Integration: Vault Agent Injector, VSO, and ESO

> **Module 06 · Course 57** — There are three mainstream ways to get Vault secrets into a Kubernetes pod: the Vault Agent Injector (sidecar), the Vault Secrets Operator (VSO), and the External Secrets Operator (ESO). They solve the same problem with different trade-offs. This module explains the architecture of each, when to choose which, and the operational gotchas that catch teams off guard.

### Module 07: Vault Agent Injector: Init Container, Sidecar, Templates, Response Wrapping

> **Module 07 · Course 57** — The Vault Agent Injector is the most common way to get secrets into K8s pods without modifying application code. It hooks into the admission webhook to mutate pod specs, adding init containers and sidecars transparently. This module covers how the injection works under the hood, every annotation that matters, template rendering, and the response wrapping pattern.

### Module 08: High Availability: Raft Integrated Storage, Snapshots, and DR Replication

> **Module 08 · Course 57** — Running a single Vault instance is a single point of failure. This module covers Raft integrated storage for HA, the Raft cluster join process, snapshot/restore for disaster recovery, performance standby nodes for read scaling, and the architecture of Vault Enterprise DR replication for multi-region deployments.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Kubernetes Auth Method: First Configuration | Hard | verifier | 45 min | 150 pts |
| 2 | KV v2: Version Rollback and Soft Delete | Medium | verifier | 30 min | 100 pts |
| 3 | Dynamic Postgres Credentials via Database Engine | Hard | verifier | 60 min | 150 pts |
| 4 | PKI: Intermediate CA Signed by Vault Root | Hard | verifier | 55 min | 150 pts |
| 5 | Vault Agent Injector: Inject Secret into Pod | Hard | verifier | 60 min | 150 pts |
| 6 | Transit Engine: Encrypt-Decrypt Roundtrip | Hard | verifier | 45 min | 150 pts |
| 7 | Lease Revocation: Kill Dynamic Credentials | Insane | verifier | 75 min | 200 pts |
| 8 | Raft Snapshot and Restore | Insane | verifier | 90 min | 200 pts |

### Challenge Objectives

**1. Kubernetes Auth Method: First Configuration:** Deploy Vault in dev mode on Kubernetes, enable the Kubernetes auth method, configure it to trust the cluster's API server, create a role bound to a ServiceAccount, and log in from a pod to prove the JWT auth flow works end to end.
**2. KV v2: Version Rollback and Soft Delete:** Write three versions of a KV v2 secret, perform a rollback to version 1, soft-delete version 2, and verify that the current version is 1 and version 2 is deleted but recoverable.
**3. Dynamic Postgres Credentials via Database Engine:** Deploy PostgreSQL and configure Vault's database secrets engine to generate dynamic credentials. Rotate the root credential. Prove the generated credentials work by running a psql query through kubectl exec.
**4. PKI: Intermediate CA Signed by Vault Root:** Create a two-tier PKI setup in Vault: a root CA at pki/ and an intermediate CA at pki_int/ signed by the root. Issue a leaf certificate from the intermediate and verify the full trust chain.
**5. Vault Agent Injector: Inject Secret into Pod:** Deploy the Vault Agent Injector webhook, annotate a pod to inject a KV v2 secret at /vault/secrets/app-config, and verify the secret file exists inside the running pod.
**6. Transit Engine: Encrypt-Decrypt Roundtrip:** Configure the Transit secrets engine, create an AES-256-GCM encryption key, encrypt a known plaintext, decrypt the ciphertext, and verify the plaintext matches. Then rotate the key and rewrap the ciphertext.
**7. Lease Revocation: Kill Dynamic Credentials:** Setup creates a live dynamic database credential lease. Trigger lease revocation via the Vault API, then prove the credential no longer works against PostgreSQL by confirming psql fails to connect.
**8. Raft Snapshot and Restore:** Setup deploys Vault with Raft integrated storage seeded with secrets. Take a Raft snapshot, deploy a second Vault instance, restore the snapshot into it, and verify that all seeded secrets are accessible in the restored Vault.

---

## Suggested Learning Order

```
Module 1: Vault Architecture: Storage Backends, Seal, and the Request Pipeline
  ↓
Module 2: Auth Methods: Kubernetes, AppRole, AWS IAM, JWT/OIDC
  ↓
Module 3: Secrets Engines: KV v2, Database, PKI, Transit
  ↓
Module 4: PKI Certificates: Intermediate CA, Roles, TTL, Revocation, cert-manager
  ↓
Module 5: Dynamic Secrets: Database Engine, Lease Management, Revocation, Rotation
  ↓
Module 6: Kubernetes Integration: Vault Agent Injector, VSO, and ESO
  ↓
Module 7: Vault Agent Injector: Init Container, Sidecar, Templates, Response Wrapping
  ↓
Module 8: High Availability: Raft Integrated Storage, Snapshots, and DR Replication
  ↓
Challenge 1: Kubernetes Auth Method: First Configuration
  ↓
Challenge 2: KV v2: Version Rollback and Soft Delete
  ↓
Challenge 3: Dynamic Postgres Credentials via Database Engine
  ↓
Challenge 4: PKI: Intermediate CA Signed by Vault Root
  ↓
Challenge 5: Vault Agent Injector: Inject Secret into Pod
  ↓
Challenge 6: Transit Engine: Encrypt-Decrypt Roundtrip
  ↓
Challenge 7: Lease Revocation: Kill Dynamic Credentials
  ↓
Challenge 8: Raft Snapshot and Restore
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
