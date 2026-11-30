# KV v2: Version Rollback and Soft Delete

Your team deployed a bad config version that broke production. You need to roll back the secret to version 1 immediately, while making sure version 2 is marked as bad (soft-deleted, not permanently destroyed — auditors want to see it existed).

This challenge has Vault running with a KV v2 secrets engine mounted at `secret/`. Your job:

1. Write three versions of `secret/app/api-config`:
   - Version 1: `api_key=v1-stable`
   - Version 2: `api_key=v2-broken`
   - Version 3: `api_key=v3-candidate`

2. Roll back: write a new version that copies version 1's value (KV v2 has no native "revert" command — you read the old version and re-write it)

3. Soft-delete version 2 (the broken one)

4. Confirm the current version has `api_key=v1-stable` and version 2 is deleted (but its metadata still exists — it's soft-deleted, not destroyed)

## Background

```
KV v2 version model:

  Write 1: api_key=v1-stable   → version 1 (current)
  Write 2: api_key=v2-broken   → version 2 (current)
  Write 3: api_key=v3-candidate → version 3 (current)

  Read v1: vault kv get -version=1 secret/app/api-config
  Revert:  vault kv put secret/app/api-config api_key=v1-stable
           → creates version 4 (content = v1 content, but it's a NEW version)

  Soft-delete version 2:
    vault kv delete -versions=2 secret/app/api-config
    → version 2 data is hidden; metadata shows deletion_time
    → can be undeleted: vault kv undelete -versions=2 secret/app/api-config
```

## Verifier Checks

- `current_version` in metadata = 4 (after rollback write)
- Version 4's `api_key` = `v1-stable`
- Version 2's metadata has a non-zero `deletion_time` (soft-deleted)
- The flag is at `secret/dojo/challenge-02`, field `flag`

## Rules of Engagement

- Namespace: `dojo-vault`
- Vault root token: `root`
- Work path: `secret/app/api-config`
- Flag path: `secret/dojo/challenge-02`
