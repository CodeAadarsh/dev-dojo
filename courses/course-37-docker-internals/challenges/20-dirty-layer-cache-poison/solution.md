# Solution: Dirty Layer Cache Poison

## Finding the flag — Path A: docker history

```bash
docker history --no-trunc dojo-leaked:latest
```

The `--no-trunc` flag is critical — without it, long command lines are truncated with `...`.

Output (the builder stage's RUN layer):
```
IMAGE          CREATED BY                                        SIZE
<missing>      /bin/sh -c mkdir -p /output && \                  ...
                echo "app_config_version=1.0" > /output/app.conf && \
                echo "feature_flags=enabled" >> /output/app.conf && \
                echo "build_token=KUBE{build_args_leak_into_layers}" >> /output/app.conf
```

The full ARG value `KUBE{build_args_leak_into_layers}` appears in the layer's CreatedBy field — stored permanently in the image config.

> **Wait, the builder stage appears in final image history?** Yes! Multi-stage builds include the history of intermediate stages in the final image's metadata. `<missing>` IMAGE IDs indicate layers from intermediate stages that weren't tagged. The history is there, the intermediate image objects are just not retained.

**Flag:** `KUBE{build_args_leak_into_layers}`

---

## Path B: Layer content (the copied file)

The ARG value was written into `/output/app.conf` in the builder stage and then copied into the final image:

```bash
# Quick check at runtime (the file is directly accessible):
docker run --rm dojo-leaked:latest cat /etc/app.conf
```

Output:
```
app_config_version=1.0
feature_flags=enabled
build_token=KUBE{build_args_leak_into_layers}
```

The copied file carries the secret directly into the final layer.

---

## Path C: docker inspect (image config)

```bash
docker inspect dojo-leaked:latest
```

Look at `.History[*].CreatedBy` — same information as docker history, in JSON form. Also check `.Config.Labels` for any leaked metadata.

---

## Understanding the Two Leak Vectors

### Vector 1: Image history (always present for ARG in RUN)

The image config JSON (embedded in every image) contains a `history` array. Each entry has a `created_by` field containing the full shell command that created the layer. When a `RUN` command uses `$ARG_VALUE`, the shell expands it before Docker records the command.

```bash
# Confirm: image config stores the history
docker save dojo-leaked:latest -o /tmp/leaked.tar
mkdir -p /tmp/leaked-unpack
tar xf /tmp/leaked.tar -C /tmp/leaked-unpack
# Find the image config JSON
CONFIG=$(cat /tmp/leaked-unpack/manifest.json | python3 -c "import sys,json; print(json.load(sys.stdin)[0]['Config'])")
# Read the history
python3 -c "
import json
with open('/tmp/leaked-unpack/$CONFIG') as f:
    cfg = json.load(f)
for h in cfg.get('history', []):
    if 'build_token' in h.get('created_by', ''):
        print(h['created_by'])
"
```

### Vector 2: File copied from builder stage

The file `/etc/app.conf` in the final stage's layer directly contains the ARG value. This is because the builder stage wrote the value to a file, and `COPY --from=builder` transferred the file (with its content) to the final stage.

---

## The Anti-Pattern Catalogue

| Pattern | Leak Vector | Visible In |
|---------|------------|-----------|
| `ARG SECRET; RUN use-$SECRET` | History | `docker history --no-trunc` |
| `ARG SECRET; RUN echo $SECRET > /file; COPY /file final` | History + File | history + layer content |
| `ENV SECRET=...` | Env + History | `docker inspect`, `docker run --env`, history |
| `COPY secrets.txt .` without `RUN rm secrets.txt` | Layer content | layer forensics (challenge 19) |
| `RUN wget http://.../$SECRET/...` | History + network | history |

---

## Hardening Preview

**The only safe approach — BuildKit secrets:**

```dockerfile
# syntax=docker/dockerfile:1
FROM alpine:3.20 AS builder
# --mount=type=secret: mounted as /run/secrets/<id>, never written to any layer
RUN --mount=type=secret,id=build_token \
    BUILD_TOKEN=$(cat /run/secrets/build_token) && \
    mkdir -p /output && \
    echo "app_config_version=1.0" > /output/app.conf && \
    echo "feature_flags=enabled" >> /output/app.conf
    # Note: build_token NOT written to any file
```

Build with:
```bash
echo "KUBE{build_args_leak_into_layers}" | docker buildx build \
  --secret id=build_token,src=/dev/stdin \
  -t my-service:v1 .
```

Result:
- `docker history` shows only the RUN command template (no secret value)
- The secret is never written to any layer or file
- `/run/secrets/build_token` only exists for the duration of that single RUN step

---

## Attacker's View

A systematic audit of a container registry for leaked ARG values:

```bash
# For each image in a registry:
for tag in $(crane ls registry.company.com/app); do
  echo "=== app:$tag ==="
  docker pull "registry.company.com/app:${tag}" 2>/dev/null
  docker history --no-trunc "registry.company.com/app:${tag}" | \
    grep -i 'token\|password\|secret\|key\|credential\|api_key' || true
done
```

This takes seconds per image and reliably finds ARG-based secrets that "should have been safe."
