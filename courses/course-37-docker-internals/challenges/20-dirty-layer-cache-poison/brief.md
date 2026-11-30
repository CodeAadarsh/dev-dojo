# Dirty Layer Cache Poison

Code review flags a Dockerfile. A junior engineer used `ARG` to pass an API key into the build, thinking it's safe because "ARGs don't persist like ENVs." Pull request comment: "This is insecure. Can you show us why?"

Your job: prove the ARG value is embedded in the final image and show where it appears.

---

## Background: ARG vs ENV — The Misconception

A common belief: `ARG` is build-time only and disappears from the final image; `ENV` persists into the container. This is **partially true** and dangerously misleading.

**What's actually true:**

| Feature | ARG | ENV |
|---------|-----|-----|
| Available during build | Yes | Yes |
| Visible in `docker run` environment | No | Yes |
| Visible in `docker history --no-trunc` | **Yes** | Yes |
| Affects layer cache | **Yes** (after first use) | Yes |
| Stored in image config | Partially | Yes |
| Visible in layer content if used in RUN | **Yes** | Yes |

The critical problem: when an `ARG` value is used in a `RUN` command, it becomes part of that layer's creation metadata and may appear in:

1. `docker history --no-trunc` (the full RUN command is recorded)
2. The image's `config.json` / build history
3. The layer content if it was written to any file

---

## The Two Leak Vectors

### Vector 1: docker history (always leaks)

```dockerfile
ARG API_KEY
RUN curl -H "Authorization: $API_KEY" https://api.example.com/data > /app/data.json
```

`docker history --no-trunc` will show:
```
/bin/sh -c curl -H "Authorization: supersecret123" https://api.example.com/data > /app/data.json
```

The full shell command — including the expanded ARG value — is stored in the image's build history.

### Vector 2: Layer content (leaks if written)

```dockerfile
ARG DB_PASS
RUN echo "password=$DB_PASS" >> /etc/app.conf
```

Even in a "cleaned-up" final stage, if the secret was written to a file and that file was `COPY`'d into the final image, it's in the final layer.

---

## Multi-Stage: False Safety

Multi-stage builds prevent layer leakage between stages — but only for layer *content*. They do **not** prevent:

1. The secret leaking in the final stage's own history if re-declared with `ARG`
2. Files copied from the builder stage that contain the secret
3. The build cache on the host retaining the secret

```dockerfile
# Stage 1: builder
FROM alpine:3.20 AS builder
ARG API_KEY
RUN curl -H "Authorization: $API_KEY" https://example.com/config > /config.json

# Stage 2: final
FROM alpine:3.20
COPY --from=builder /config.json /app/config.json   ← /config.json has the secret!
# ARG API_KEY NOT redeclared here — won't appear in final stage history
# But the COPIED FILE still contains the secret
```

---

## The Scenario

An image `dojo-leaked:latest` was built with a Dockerfile that misuses `ARG` and multi-stage builds. The final image has leaked the build secret in **two places**:

1. `docker history --no-trunc` shows the ARG value in a RUN command
2. A copied file inside the final image contains the secret

Your job: **find both leak vectors and extract the flag**, which is the leaked ARG value.

---

## Mission

Extract the flag from `dojo-leaked:latest`. Two discovery paths:

**Path A — docker history:**
```bash
docker history --no-trunc dojo-leaked:latest
# Look for a RUN layer that expands an ARG value
```

**Path B — layer inspection (more thorough):**
```bash
docker save dojo-leaked:latest -o /tmp/leaked.tar
mkdir -p /tmp/leaked-unpack
tar -xf /tmp/leaked.tar -C /tmp/leaked-unpack
# Check each layer's content for the leaked value
```

**Path C — docker inspect (image config):**
```bash
docker inspect dojo-leaked:latest
# Check .Config.Labels and .History[*].CreatedBy
```

---

## The Anti-Pattern Name

The flag names the mechanism. When you've found the leaked value, the flag string tells you **what Dockerfile anti-pattern caused it**.

---

## Why This Matters in Production

ARG abuse is in the OWASP Top 10 for containers. Real incidents:
- Engineers pass `--build-arg GITHUB_TOKEN=...` for private package installs
- The token appears in `docker history` for every image in the registry
- Anyone with registry pull access (which is usually everyone) can read it
- The token is never rotated because "it's not in the final image"

---

## The Correct Approach

```dockerfile
# syntax=docker/dockerfile:1
FROM alpine:3.20 AS fetcher
# --mount=type=secret: secret is accessible only during this RUN
# It NEVER appears in any layer or history
RUN --mount=type=secret,id=api_key \
    API_KEY=$(cat /run/secrets/api_key) && \
    curl -H "Authorization: $API_KEY" https://api.example.com/data > /config.json

FROM alpine:3.20
COPY --from=fetcher /config.json /app/config.json
# config.json contains the API RESPONSE, not the key itself — only safe if the response is non-sensitive
```

---

## Setup

```bash
bash courses/course-37-docker-internals/challenges/20-dirty-layer-cache-poison/setup.sh
```

After setup, `dojo-leaked:latest` is in your local Docker images. No running container needed — the flag is in the image metadata.
