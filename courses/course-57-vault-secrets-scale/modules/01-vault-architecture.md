# Vault Architecture: Storage Backends, Seal, and the Request Pipeline

> **Module 01 · Course 57** — Before configuring a single secrets engine, you need to understand what happens inside Vault when a request arrives, why the barrier matters, and how Raft keeps every byte durable. These internals determine your HA model, your incident-response playbook, and what "encrypted at rest" actually means.

---

## The Vault Process Model

```
Client Request
     │
     ▼
┌──────────────────────────────────────────────────────┐
│  Vault Server Process                                 │
│                                                      │
│  ┌───────────────────────────────────────────────┐   │
│  │  API Layer  (HTTPS :8200)                     │   │
│  │  TLS termination, rate limiting, audit pre-   │   │
│  │  logging, auth token check                   │   │
│  └────────────────────┬──────────────────────────┘   │
│                       │                              │
│  ┌────────────────────▼──────────────────────────┐   │
│  │  Router                                       │   │
│  │  Dispatches to: auth methods, secrets engines │   │
│  │  system backend, identity store, audit        │   │
│  └────────────────────┬──────────────────────────┘   │
│                       │                              │
│  ┌────────────────────▼──────────────────────────┐   │
│  │  Barrier  (AES-256-GCM encryption layer)      │   │
│  │  All reads/writes go through here             │   │
│  │  Key held only in memory — lost on restart    │   │
│  └────────────────────┬──────────────────────────┘   │
│                       │                              │
│  ┌────────────────────▼──────────────────────────┐   │
│  │  Physical Storage Backend                     │   │
│  │  Consul  /  Raft (integrated)  /  S3 / etcd   │   │
│  │  Sees only encrypted bytes, never plaintext   │   │
│  └───────────────────────────────────────────────┘   │
└──────────────────────────────────────────────────────┘
```

**Key invariant:** The storage backend stores only ciphertext. The barrier key (master key) is never written to disk — it lives in process memory. If the process restarts, Vault is sealed and must be unsealed before it can serve any requests.

---

## Storage Backends

### Consul (deprecated for new installs)

Consul was the first HA backend: Vault writes to Consul's KV store, multiple Vault nodes share the same Consul cluster, and HA failover happens via Consul session locks.

```
Vault node 1 (active)  ─── lock session ──▶  Consul cluster
Vault node 2 (standby) ───── watches  ──────▶  Consul cluster
Vault node 3 (standby) ───── watches  ──────▶  Consul cluster
                                               └── KV: vault/*
```

Operational burden: you now need to operate both Vault and a production Consul cluster. HashiCorp stopped recommending Consul-backed Vault for new deployments in 2021.

### Raft Integrated Storage (recommended)

Raft is built directly into Vault (since 1.4). No external storage service required. Vault nodes form their own Raft cluster, elect a leader, and replicate all writes across a quorum.

```
Vault node 1 (Raft leader)   ─── replication ──▶  node 2
                              ─── replication ──▶  node 3
                              local disk: /vault/data/raft/
```

A write is committed only when a quorum (⌊n/2⌋+1) of nodes acknowledge it. For a 3-node cluster, any single node failure is tolerated.

```bash
# Join a node to an existing Raft cluster
vault operator raft join http://vault-0.vault-internal:8200

# Check cluster state
vault operator raft list-peers

# Output:
# Node       Address                        State       Voter
# vault-0    vault-0.vault-internal:8201    leader      true
# vault-1    vault-1.vault-internal:8201    follower    true
# vault-2    vault-2.vault-internal:8201    follower    true
```

Raft storage file layout (inside each node's data dir):

```
/vault/data/
  raft/
    raft.db          ← BoltDB: Raft log entries
    snapshots/       ← periodic state snapshots
  vault.db           ← BoltDB: encrypted K/V data
```

---

## The Barrier and the Master Key

The barrier uses AES-256-GCM. Every write to storage is encrypted with the barrier key. The barrier key itself is split using Shamir secret sharing and distributed to operators as key shares.

```
Master Key (256-bit random)
       │
       ▼
  Shamir Split  (default: 5 shares, threshold 3)
       │
  ┌────┴─────────────────────────────────┐
  │  Share 1  Share 2  Share 3  Share 4  Share 5  │
  │  (given to 5 different operators)            │
  └──────────────────────────────────────────────┘
```

On Vault init:

```bash
vault operator init -key-shares=5 -key-threshold=3

# Output (store securely — these are shown ONCE):
# Unseal Key 1: abc...
# Unseal Key 2: def...
# Unseal Key 3: ghi...
# Unseal Key 4: jkl...
# Unseal Key 5: mno...
# Initial Root Token: hvs.xxxxx
```

On restart (sealed state):

```bash
# Any 3-of-5 key holders must each run:
vault operator unseal <their-share>
# After the 3rd share, barrier is unsealed, Vault serves requests
```

**Auto-unseal:** In cloud environments, Vault can auto-unseal by wrapping the master key with a cloud KMS key (AWS KMS, GCP KMS, Azure Key Vault). The unseal operation happens automatically on restart — no human intervention. The cloud KMS never sees the master key; it only wraps/unwraps it.

```
# config.hcl
seal "awskms" {
  region     = "us-east-1"
  kms_key_id = "arn:aws:kms:us-east-1:123456789:key/abc-def"
}
```

---

## Audit Devices

Every request to Vault — authenticated or not — can be written to an audit log. Audit devices are write-ahead: if all configured audit devices fail to write, Vault rejects the request entirely. This prevents silent audit gaps.

```bash
# Enable file audit
vault audit enable file file_path=/vault/audit/vault-audit.log

# Enable syslog audit
vault audit enable syslog

# Enable socket audit (send to log aggregator)
vault audit enable socket address=logstash.internal:5000 socket_type=tcp
```

Audit log entry structure:

```json
{
  "time": "2026-11-25T10:00:00.123Z",
  "type": "request",
  "auth": {
    "client_token": "hmac-sha256:abc...",
    "accessor": "auth_kubernetes_abc123",
    "policies": ["default", "app-policy"],
    "token_type": "service",
    "metadata": {
      "role": "my-app",
      "service_account_name": "my-app",
      "service_account_namespace": "production"
    }
  },
  "request": {
    "id": "req-uuid",
    "operation": "read",
    "path": "database/creds/app-role",
    "remote_address": "10.0.0.5"
  }
}
```

**HMAC token values:** The audit log HMACs all token values so the log itself cannot be used to replay requests. All entries for the same token have the same HMAC value across the log — allowing correlation without exposure.

---

## The Request Pipeline in Detail

```
1. TLS termination (Vault listener)
2. Rate limiting (if configured)
3. Audit device: pre-request log entry written
4. Auth token lookup: is the token valid? is it expired? is it revoked?
5. Policy check: does this token's policies allow this path + operation?
6. Route to backend (secrets engine or auth method)
7. Backend executes (may read/write through barrier to storage)
8. Audit device: post-request log entry written
9. Response returned to client
```

Steps 3 and 8 are synchronous — the request does not proceed if the audit write fails. This is why Vault operators configure at least two audit devices in production: if disk fills and the file audit device fails, the syslog device keeps things running.

---

## Performance Standby Nodes

Vault Enterprise (and Vault 1.9+ Community for reads) supports performance standby nodes that can serve non-mutating requests (GET operations) without forwarding to the leader. This scales read throughput horizontally.

```
Write request  ───▶  Leader node   ───▶  Raft commit + replicate
Read request   ───▶  Any standby   ───▶  Read from local BoltDB
```

For CE Vault, standby nodes forward all requests to the leader. Performance standbys require an Enterprise license.

---

## Operational Checklist

| Concern | Setting |
|---------|---------|
| Key shares | `-key-shares=5 -key-threshold=3` for teams; auto-unseal for automation |
| Storage | Raft for new installs; 3+ nodes for HA |
| Audit | File + syslog/socket in production; never zero audit devices |
| TLS | Always TLS on the listener; pin certs in Kubernetes |
| Snapshots | `vault operator raft snapshot save` daily to object storage |
| Tokens | Use short TTLs (1h) with renewable tokens; never use root token in production |

---

## Key Takeaways

- The storage backend stores only AES-256-GCM ciphertext — a compromised backend gives an attacker nothing without the barrier key.
- The master key lives only in memory; every restart requires an unseal operation (or auto-unseal via KMS).
- Raft is the recommended storage backend: no external dependency, quorum-based HA, built-in snapshots.
- Audit devices are synchronous write-ahead: Vault rejects requests rather than silently dropping audit events.
- The request pipeline is: TLS → rate limit → pre-audit → auth → policy → backend → post-audit → response.


## Debugging Vault Architecture and Seal

Most Vault startup failures are seal-related or storage-related—the two must be diagnosed independently because a sealed Vault returns 503 for every request.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `vault status` returns `connection refused` | Vault process not running or listener TLS mismatch | Check pod logs; verify `tls_cert_file` and `tls_key_file` paths exist |
| `vault status` shows `Sealed: true` after restart | Auto-unseal KMS unreachable or credentials expired | Check cloud KMS connectivity; verify IAM role or access key on the Vault pod |
| `Error initializing HA storage: leader not found` | Raft cluster joining wrong peer address | Verify `retry_join.leader_api_addr` matches `api_addr` of existing peers |
| Vault initialised but `vault operator unseal` fails | Wrong unseal key share provided | Check key share count (`-key-threshold`); ensure correct PGP-decoded key |
| Audit log writes failing | Audit file backend disk full or permissions wrong | Check disk usage; ensure Vault process user owns the audit log path |
| Vault pod keeps restarting with `SIGKILL` | OOM: Vault cache size too large | Set `cache_size` in config; ensure `limits.memory` ≥ 512Mi |
| Requests return 429 Too Many Requests | Rate limiting enabled with low `rate` | Tune `listener.tcp.max_request_size` and rate limit policy |
| `vault operator raft list-peers` shows stale node | Dead node not removed; Autopilot not configured | Enable Autopilot: `vault operator raft autopilot set-config -cleanup-dead-servers=true` |

### Diagnose each

```bash
# Check seal status and storage backend health
vault status -format=json | jq '{sealed: .sealed, ha_enabled: .ha_enabled, active_node: .active_node}'

# Check Raft peers
vault operator raft list-peers

# Inspect audit log for recent errors
tail -100 /vault/logs/audit.log | jq '.type' | sort | uniq -c

# Check KMS auto-unseal connectivity (AWS example)
aws kms describe-key --key-id <vault-kms-key-id> --region <region>

# View Vault pod logs filtered for errors
kubectl logs -n vault vault-0 | grep -i "error\|fatal\|panic" | tail -20
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. What is the Vault barrier, and why does encrypting the storage backend with the barrier key mean a compromised Consul cluster is not a secret leak?
2. Describe the difference between an unseal key and an auto-unseal configuration. When would you use each?
3. What is the minimum number of Raft nodes for a quorum-tolerant cluster that can survive one node failure?
4. A Vault pod restarts and returns 503. What is the first command you run, and what output tells you if it is a seal issue?
5. What are Vault audit devices and why does Vault reject requests when all audit devices fail to write?
6. What happens to in-flight requests when the Vault leader steps down during a Raft election?
7. The Vault request pipeline runs: TLS → rate limit → pre-audit → auth → policy → backend → post-audit → response. At which step does a 403 `permission denied` error originate?
8. You run `vault operator init -key-shares=5 -key-threshold=3`. How many unseal keys are required to unseal, and how many can be lost?
9. What does `vault operator raft snapshot save` capture, and what does it NOT capture?

➡ Next: Module 2 — Auth Methods (`02-auth-methods.md`)