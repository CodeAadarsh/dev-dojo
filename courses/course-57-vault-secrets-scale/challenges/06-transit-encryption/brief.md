# Transit Engine: Encrypt-Decrypt Roundtrip

Your team needs to store sensitive customer data in a database without the database ever seeing plaintext values. The Transit secrets engine is encryption-as-a-service: your application sends plaintext, Vault returns ciphertext; the key never leaves Vault.

## Tasks

1. Enable the Transit secrets engine
2. Create a key named `customer-data` (default: AES-256-GCM96)
3. Encrypt the string `vault-dojo-secret-payload` (base64-encode it first)
4. Record the ciphertext (starts with `vault:v1:`)
5. Decrypt the ciphertext and verify it matches the original
6. Rotate the key: `vault write -f transit/keys/customer-data/rotate`
7. Rewrap the original ciphertext to the new key version
8. Confirm the rewrapped ciphertext starts with `vault:v2:`

## Verifier Checks

- `transit/keys/customer-data` exists with `latest_version >= 2` (after rotation)
- Encrypting `dmF1bHQtZG9qby1zZWNyZXQtcGF5bG9hZA==` (the base64 of the target plaintext) returns a ciphertext
- Decrypting that ciphertext returns `dmF1bHQtZG9qby1zZWNyZXQtcGF5bG9hZA==` (the base64 form)
- A `vault:v2:` prefix ciphertext exists (after rewrap)

The flag is at `secret/dojo/challenge-06`, field `flag`.

## Rules of Engagement

- Namespace: `dojo-vault`
- Vault root token: `root`
- Key name: `customer-data`
- Plaintext to encrypt (base64): `dmF1bHQtZG9qby1zZWNyZXQtcGF5bG9hZA==`
  (this is `base64('vault-dojo-secret-payload')`)
