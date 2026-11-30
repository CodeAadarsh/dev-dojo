# Challenge 02: KV v2 Versioning — Solution

## Step 1: Exec into Vault Pod

```bash
VAULT_POD=$(kubectl get pod -n dojo-vault -l app=vault -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-vault "$VAULT_POD" -- sh
export VAULT_ADDR=http://127.0.0.1:8200
export VAULT_TOKEN=root
```

## Step 2: Enable KV v2 (already done by setup, but idempotent)

```bash
vault secrets enable -path=secret kv-v2 2>/dev/null || true
```

## Step 3: Write 3 Versions

```bash
vault kv put secret/app/api-config api_key=v1-stable
# Key              Value
# current_version  1

vault kv put secret/app/api-config api_key=v2-broken
# Key              Value
# current_version  2

vault kv put secret/app/api-config api_key=v3-candidate
# Key              Value
# current_version  3
```

## Step 4: Rollback — Read v1 and Re-Write

There is no native `vault kv rollback` command in CE Vault. The pattern is to read the target version and re-write it:

```bash
# Read version 1's value
V1=$(vault kv get -version=1 -field=api_key secret/app/api-config)
echo "Restoring: $V1"  # v1-stable

# Write it back — creates version 4
vault kv put secret/app/api-config api_key="$V1"
# Key              Value
# current_version  4
```

## Step 5: Soft-Delete Version 2

```bash
vault kv delete -versions=2 secret/app/api-config
# Success! Data written to: secret/delete/app/api-config

# Verify: metadata shows deletion_time for version 2
vault kv metadata get secret/app/api-config
# Versions section shows version 2 with a deletion_time
```

## Step 6: Verify State

```bash
vault kv get -field=api_key secret/app/api-config
# v1-stable   ← current is version 4 with v1-stable

vault kv get -version=2 secret/app/api-config
# No value returned (soft-deleted)

# Version 2 metadata still exists (not destroyed)
vault kv metadata get secret/app/api-config
# version 2: deletion_time=<timestamp>, destroyed=false
```

## Step 7: Get the Flag

```bash
vault kv get -field=flag secret/dojo/challenge-02
# KUBE{kv2_rollback_soft_delete_version_control}
```

**Flag: `KUBE{kv2_rollback_soft_delete_version_control}`**

---

## KV v2 Version State Machine

```
Write  → version exists, deletion_time=n/a, destroyed=false (readable)
Delete → version soft-deleted, deletion_time=<ts>, destroyed=false (not readable, recoverable)
Undelete → back to exists state (destruction_time cleared)
Destroy → version destroyed, destroyed=true (data gone forever, metadata kept)
```

Soft delete is the default for `vault kv delete`. Use `vault kv destroy` only when you need GDPR-style permanent removal.
