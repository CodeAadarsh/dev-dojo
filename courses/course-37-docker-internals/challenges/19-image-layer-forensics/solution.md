# Solution: Image Layer Forensics

## Step 1 — Export the image

```bash
docker save dojo-forensics:latest -o /tmp/forensics.tar
mkdir -p /tmp/forensics-unpack
tar -xf /tmp/forensics.tar -C /tmp/forensics-unpack
ls /tmp/forensics-unpack/
```

The extracted directory contains:
- `manifest.json` — the ordered list of layer tar paths
- `<image-config-hash>.json` — image metadata
- One directory per layer, each containing a `layer.tar`

## Step 2 — Read the manifest to find layer order

```bash
cat /tmp/forensics-unpack/manifest.json
```

Output (formatted):
```json
[
  {
    "Config": "sha256:abc123...json",
    "RepoTags": ["dojo-forensics:latest"],
    "Layers": [
      "sha256:aaa.../layer.tar",   <- Layer 0: alpine base
      "sha256:bbb.../layer.tar",   <- Layer 1: wrote .credentials  ← TARGET
      "sha256:ccc.../layer.tar",   <- Layer 2: apk add curl
      "sha256:ddd.../layer.tar",   <- Layer 3: rm .credentials (whiteout)
      "sha256:eee.../layer.tar"    <- Layer 4: copy app.sh
    ]
  }
]
```

## Step 3 — Find which layer contains the credentials

Search all layers for `.credentials`:

```bash
for layer_dir in /tmp/forensics-unpack/*/; do
  layer_tar="${layer_dir}layer.tar"
  if [ -f "$layer_tar" ]; then
    FILES=$(tar -tf "$layer_tar" 2>/dev/null | grep -i 'credentials' || true)
    if [ -n "$FILES" ]; then
      echo "Found in: $layer_tar"
      echo "Files: $FILES"
    fi
  fi
done
```

This will identify Layer 1's tar as containing `root/.credentials`.

## Step 4 — Extract the credentials from that layer

```bash
# Replace <bbb-digest> with the actual digest found in Step 3
LAYER_TAR="/tmp/forensics-unpack/<bbb-digest>/layer.tar"

# Extract and display the credentials file
tar -xOf "$LAYER_TAR" root/.credentials
```

Output:
```
KUBE{deleted_layers_never_forget}
DB_HOST=prod-db.internal
DB_USER=admin
```

**Flag:** `KUBE{deleted_layers_never_forget}`

---

## Understanding the Whiteout

Look at Layer 3 (the `rm` layer):

```bash
# Find the whiteout layer (the rm -f /root/.credentials layer)
for layer_dir in /tmp/forensics-unpack/*/; do
  layer_tar="${layer_dir}layer.tar"
  if [ -f "$layer_tar" ]; then
    WHITEOUT=$(tar -tf "$layer_tar" 2>/dev/null | grep '.wh.' || true)
    if [ -n "$WHITEOUT" ]; then
      echo "Whiteout in: $layer_tar"
      echo "Files: $WHITEOUT"
    fi
  fi
done
```

You'll find `root/.wh..credentials` in the deletion layer. That's the OCI whiteout marker — OverlayFS uses it to hide the file at runtime, but the original layer is untouched.

---

## Alternative: Using docker inspect

```bash
docker inspect dojo-forensics:latest
```

Shows `RootFS.Layers` — the ordered list of layer digests. The second digest (index [1]) is the one that added `.credentials`.

You can also use:

```bash
docker history dojo-forensics:latest --no-trunc
```

Output:
```
IMAGE          CREATED BY                                      SIZE
...            RUN chmod +x /usr/local/bin/app                ...
...            COPY app.sh /usr/local/bin/app                 ...
...            RUN rm -f /root/.credentials                   ...  ← deletion
...            RUN apk add --no-cache curl ca-certificates    ...
...            RUN mkdir -p /root && echo "KUBE{...}"...     ...  ← secret here
...            FROM alpine:3.20                               ...
```

The history shows each layer's command and approximate size. The secret layer shows in the command (with `--no-trunc`).

---

## Attacker's View

A container registry is a goldmine for credentials:

1. Pull any image with `docker pull registry.company.com/service:latest`
2. Run `docker save ... -o image.tar && tar xf image.tar`
3. For each layer: `tar -tf layer.tar | grep -i 'credential\|password\|secret\|key\|token'`
4. Extract and profit

Automated tools: `truffleHog`, `dive`, `container-layer-squash` can do this in one command.

---

## Hardening Preview

**BuildKit build secrets (the right way):**

```dockerfile
# syntax=docker/dockerfile:1
FROM alpine:3.20

# Secret is passed at build time, never written to any layer
RUN --mount=type=secret,id=db_credentials \
    DB_CREDS=$(cat /run/secrets/db_credentials) && \
    configure-app --credentials "$DB_CREDS"
```

Build with:
```bash
docker buildx build --secret id=db_credentials,src=./credentials.txt .
```

The secret file is mounted as a tmpfs inside the build container for the duration of that RUN instruction only. It never appears in any layer.

**Multi-stage builds:**

```dockerfile
FROM alpine:3.20 AS builder
# Do secret stuff here
RUN ...

FROM alpine:3.20 AS final
# COPY only the artifacts, not the layers that had secrets
COPY --from=builder /app/binary /usr/local/bin/app
# The builder stage's layers (including any secrets) are NOT in the final image
```
