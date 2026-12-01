# High Availability: Raft Integrated Storage, Snapshots, and DR Replication

> **Module 08 · Course 57** — Running a single Vault instance is a single point of failure. This module covers Raft integrated storage for HA, the Raft cluster join process, snapshot/restore for disaster recovery, performance standby nodes for read scaling, and the architecture of Vault Enterprise DR replication for multi-region deployments.

---

## Raft Integrated Storage Architecture

Raft is a consensus algorithm that ensures all nodes in a cluster agree on the same sequence of operations. Vault 1.4+ ships with Raft built in — no Consul or external storage required.

```
                    ┌──────────────┐
                    │  Vault Node 1 │  ← Active leader
                    │  (Raft leader)│
                    └──────┬───────┘
                           │  replicate log entries
              ┌────────────┴───────────┐
              ▼                        ▼
   ┌──────────────┐          ┌──────────────┐
   │  Vault Node 2 │          │  Vault Node 3 │
   │  (follower)   │          │  (follower)   │
   └──────────────┘          └──────────────┘
```

**Write path:**
1. Client sends write to any node.
2. Non-leader nodes proxy the request to the leader.
3. Leader appends entry to its Raft log.
4. Leader replicates to followers.
5. When a quorum (2 of 3) acknowledges, entry is committed.
6. Leader applies entry to storage and responds to client.

**Fault tolerance:** A 3-node cluster tolerates 1 node failure. A 5-node cluster tolerates 2.

For production: **5 nodes** deployed across 3 availability zones (2+2+1 or 2+1+2). With 3 nodes, a single zone failure where your 2 nodes live takes down the cluster.

---

## Raft Configuration

```hcl
# /vault/config/vault.hcl
ui            = false
disable_mlock = true  # Required in containers; use Linux memory locking in bare metal

storage "raft" {
  path    = "/vault/data"
  node_id = "vault-0"

  # Retry join: attempt to join these addresses on startup
  retry_join {
    leader_api_addr         = "https://vault-0.vault-internal:8200"
    leader_ca_cert_file     = "/vault/tls/ca.crt"
    leader_client_cert_file = "/vault/tls/tls.crt"
    leader_client_key_file  = "/vault/tls/tls.key"
  }
  retry_join {
    leader_api_addr         = "https://vault-1.vault-internal:8200"
    leader_ca_cert_file     = "/vault/tls/ca.crt"
    leader_client_cert_file = "/vault/tls/tls.crt"
    leader_client_key_file  = "/vault/tls/tls.key"
  }
  retry_join {
    leader_api_addr         = "https://vault-2.vault-internal:8200"
    leader_ca_cert_file     = "/vault/tls/ca.crt"
    leader_client_cert_file = "/vault/tls/tls.crt"
    leader_client_key_file  = "/vault/tls/tls.key"
  }
}

listener "tcp" {
  address       = "0.0.0.0:8200"
  cluster_addr  = "https://vault-0.vault-internal:8201"
  tls_cert_file = "/vault/tls/tls.crt"
  tls_key_file  = "/vault/tls/tls.key"
}

api_addr     = "https://vault-0.vault-internal:8200"
cluster_addr = "https://vault-0.vault-internal:8201"
```

The `cluster_addr` port (8201) is for Raft replication and cluster RPC — different from the API port (8200).

---

## Cluster Bootstrap

```bash
# Node 0: initialize the cluster (first time only)
vault operator init \
  -key-shares=5 \
  -key-threshold=3

# Save the 5 unseal keys and root token IMMEDIATELY — shown only once

# Unseal node 0 (3 operators each provide their key share)
vault operator unseal <share-1>
vault operator unseal <share-2>
vault operator unseal <share-3>

# Node 0 is now active (Raft leader for a 1-node cluster)

# Start node 1 and node 2 — they auto-join via retry_join
# After starting, unseal each one:
vault operator unseal <share-1>
vault operator unseal <share-2>
vault operator unseal <share-3>

# Verify cluster state
vault operator raft list-peers

# Node       Address                        State       Voter
# vault-0    vault-0.vault-internal:8201    leader      true
# vault-1    vault-1.vault-internal:8201    follower    true
# vault-2    vault-2.vault-internal:8201    follower    true
```

### Manual Join (without retry_join)

```bash
# On vault-1 (after starting, before unsealing):
vault operator raft join https://vault-0.vault-internal:8200

# Then unseal
vault operator unseal <share>
```

---

## Snapshots: Backup and Restore

Raft snapshots capture the full Vault state at a point in time — all secrets, policies, auth methods, and metadata. Snapshots are taken from the leader and contain the encrypted data (barrier key not included).

### Manual Snapshot

```bash
# Take a snapshot (requires operator permissions)
vault operator raft snapshot save /tmp/vault-snapshot-$(date +%Y%m%d-%H%M%S).snap

# Inspect snapshot metadata
vault operator raft snapshot info /tmp/vault-snapshot-*.snap
```

### Automated Snapshot to Object Storage

```bash
#!/usr/bin/env bash
# Run as a Kubernetes CronJob every 6 hours
set -euo pipefail
export VAULT_ADDR=https://vault.dojo-vault.svc:8200
export VAULT_TOKEN=$(cat /vault-token/token)

SNAPSHOT_FILE="/tmp/vault-$(date +%Y%m%d-%H%M%S).snap"
vault operator raft snapshot save "$SNAPSHOT_FILE"

# Upload to S3 (or gcs, azure, etc.)
aws s3 cp "$SNAPSHOT_FILE" "s3://my-vault-backups/snapshots/"
rm -f "$SNAPSHOT_FILE"
```

### Snapshot Restore

Restore replaces the entire Vault state with the snapshot. All changes after the snapshot timestamp are lost.

```bash
# Restore from snapshot (must be run on the leader)
# WARNING: This wipes current state and replaces it with the snapshot
vault operator raft snapshot restore \
  -force \
  /tmp/vault-snapshot-20261125-120000.snap

# After restore, Vault is unsealed automatically if the same unseal keys are used
# (The snapshot contains the same barrier-encrypted data)
```

**Restore caveats:**
- If the barrier key (master key) changed between backup and restore, the restore will fail because the snapshot's ciphertext cannot be decrypted with the new key.
- After restore, all tokens issued after the snapshot timestamp are invalid. Applications using Vault Agent will re-authenticate automatically.

---

## Performance Standby Nodes (Vault Enterprise)

In Vault Enterprise, standby nodes can serve non-mutating requests (GET operations) locally without forwarding to the leader. This scales read throughput for high-read workloads (certificate issuance, secret reads).

```
# Enterprise: perf standbys serve reads
Write  ──▶  Leader
Read   ──▶  Any node (local read from BoltDB)

# CE: standbys forward everything to leader
Write  ──▶  Leader (via forwarding)
Read   ──▶  Leader (via forwarding)
```

For CE Vault, deploy a load balancer that routes all traffic to the active leader. Use the health endpoint to identify the leader:

```bash
# GET /v1/sys/health returns:
#   200 — initialized, unsealed, active (leader)
#   429 — unsealed, standby
#   473 — unsealed, performance standby (Enterprise)
#   501 — not initialized
#   503 — sealed

# Kubernetes Service targeting active node:
# readinessProbe on /v1/sys/health expects HTTP 200
```

---

## DR Replication (Vault Enterprise)

DR (Disaster Recovery) replication keeps a secondary Vault cluster in sync with a primary. The secondary is a hot standby — it has all the data but cannot serve requests until promoted.

```
Primary cluster (us-east-1)
  │  Raft replication within cluster
  │  DR replication (async)
  ▼
Secondary cluster (eu-west-1)
  - Sealed (cannot serve requests)
  - Receives all data from primary
  - On DR event: promoted to primary
```

Performance replication (Enterprise) is different: the secondary can serve read requests. It's used for geographic load distribution, not just DR.

```
Primary  ──── performance replication ────▶  Secondary (read-only)
                                              Serves read requests locally
                                              Writes forwarded to primary
```

### DR Failover Procedure

```bash
# Step 1: Generate a DR operation token on the primary (requires quorum of unseal keys)
# (run when primary is still alive)
vault operator generate-root \
  -dr-token \
  -init

# Step 2: If primary is dead, generate DR token from key shares
vault operator generate-root \
  -dr-token \
  -nonce=<nonce>
# Provide unseal key shares until quorum

# Step 3: Promote secondary
vault operator replication dr promote -dr-operation-token=<token>

# Secondary is now the active primary
# Update DNS to point to new primary
```

---

## Kubernetes HA Deployment with Helm

The official Vault Helm chart deploys a StatefulSet with one pod per Raft node:

```bash
helm repo add hashicorp https://helm.releases.hashicorp.com

helm install vault hashicorp/vault \
  --namespace dojo-vault \
  --create-namespace \
  --set server.ha.enabled=true \
  --set server.ha.replicas=3 \
  --set server.ha.raft.enabled=true \
  --set server.image.tag=1.16.1 \
  --set injector.enabled=true
```

StatefulSet gives each pod a stable hostname: `vault-0`, `vault-1`, `vault-2`. The headless service `vault-internal` resolves each pod by ordinal: `vault-0.vault-internal.dojo-vault.svc.cluster.local`.

### Post-Install Bootstrap

```bash
# Initialize on vault-0
kubectl exec vault-0 -n dojo-vault -- vault operator init \
  -key-shares=5 -key-threshold=3

# Unseal all three nodes
for pod in vault-0 vault-1 vault-2; do
  kubectl exec -n dojo-vault $pod -- vault operator unseal <key-share-1>
  kubectl exec -n dojo-vault $pod -- vault operator unseal <key-share-2>
  kubectl exec -n dojo-vault $pod -- vault operator unseal <key-share-3>
done

# Join vault-1 and vault-2 to the Raft cluster
kubectl exec vault-1 -n dojo-vault -- vault operator raft join \
  http://vault-0.vault-internal:8200

kubectl exec vault-2 -n dojo-vault -- vault operator raft join \
  http://vault-0.vault-internal:8200
```

---

## Operational Runbooks

### Raft Node Replacement

```bash
# Remove a failed node from the cluster
vault operator raft remove-peer <node-id>

# Start a new node and let retry_join re-add it
# The new node downloads a snapshot from the leader and joins
```

### Storage Compaction

Raft log grows over time. Vault periodically takes snapshots and truncates the log, but you can trigger this manually:

```bash
vault operator raft autopilot get-config
vault operator raft autopilot set-config \
  -dead-server-last-contact-threshold=10m \
  -cleanup-dead-servers=true \
  -min-quorum=3
```

---

## Key Takeaways

- Raft integrated storage eliminates the Consul dependency — deploy 3 or 5 Vault nodes and you have HA.
- Always deploy an odd number of nodes (3 or 5) across multiple availability zones.
- Snapshots capture full encrypted state; automate them to object storage every 6 hours.
- Snapshot restore is a full state replacement — all tokens and leases after the snapshot are invalidated.
- CE standbys forward all requests to the leader; design your load balancer to route to the active node only.
- DR replication (Enterprise) enables cross-region failover; performance replication enables read scaling.
