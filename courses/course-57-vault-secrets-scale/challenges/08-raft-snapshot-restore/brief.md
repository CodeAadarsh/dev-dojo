# Raft Snapshot and Restore

Your primary Vault cluster (single node Raft for the lab) needs a DR drill. You will take a Raft snapshot, deploy a second Vault instance, restore the snapshot into it, and confirm all secrets survived the restore.

The setup deploys `vault-primary` with Raft storage, initializes it, and seeds:
- `secret/dojo/challenge-08` with `flag=KUBE{...}`
- `secret/restore-test/database` with `password=restored-successfully`
- The root token and unseal key are written to a ConfigMap for the drill

Your job:
1. Take a Raft snapshot from `vault-primary`: `vault operator raft snapshot save /tmp/snap.snap`
2. Copy the snapshot out of the pod to your workstation (or directly to the restore pod)
3. Deploy `vault-restore` — a second Vault instance with Raft storage, uninitialized
4. Initialize `vault-restore` and restore the snapshot: `vault operator raft snapshot restore -force /tmp/snap.snap`
5. The restore pod now has the same data as `vault-primary`
6. The verifier checks that `vault-restore` can serve `secret/dojo/challenge-08` using the same root token

## Important: Snapshot Barrier Key

A Raft snapshot contains only encrypted data. The barrier key (master key) is NOT in the snapshot — it is derived from the unseal keys. Because `vault-primary` was initialized with auto-unseal (dev mode uses a fixed dev root token and an in-memory barrier), the restore pod must be initialized from the snapshot.

When you restore a snapshot into an uninitialized Vault, the snapshot's encrypted data is loaded. The unseal keys from the original cluster unseal it.

In this lab, `vault-primary` runs in dev mode so the barrier is unsealed by the dev root token (`root`). The restore pod also runs in dev mode with the same root token — the snapshot restore replaces dev mode's in-memory data with the snapshot's data.

## Verifier Checks

- `vault-restore` pod is Running
- `vault kv get -field=flag secret/dojo/challenge-08` returns the flag (from `vault-restore`)
- `vault kv get -field=password secret/restore-test/database` returns `restored-successfully`

## Rules of Engagement

- Namespace: `dojo-vault`
- Primary Vault pod label: `app=vault-primary`
- Restore Vault pod label: `app=vault-restore`
- Vault root token: `root`
- Snapshot path inside pod: `/tmp/vault-snap.snap`
