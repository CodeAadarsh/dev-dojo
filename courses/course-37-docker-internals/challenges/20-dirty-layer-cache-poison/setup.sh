#!/usr/bin/env bash
set -euo pipefail

IMAGE="dojo-leaked:latest"
BUILD_DIR="/tmp/dojo-leaked-build"

echo "==> Setting up challenge: 20-dirty-layer-cache-poison"

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker is not available. Install Docker Desktop and try again." >&2
  exit 1
fi

# Remove existing image (idempotent)
docker rmi -f "$IMAGE" 2>/dev/null || true
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR/builder-files"

# The leaked secret / flag
SECRET="KUBE{build_args_leak_into_layers}"

# A "data file" that the builder stage produces using the secret ARG
# In a real scenario this would be fetched from an API using the key
cat > "$BUILD_DIR/generate-config.sh" <<'GENEOF'
#!/bin/sh
# This simulates a build step that uses a secret ARG
echo "app_config_version=1.0" > /output/app.conf
echo "feature_flags=enabled" >> /output/app.conf
# The script writes the actual secret into the config — the COPY in final stage carries it
echo "build_token=${BUILD_TOKEN}" >> /output/app.conf
GENEOF

# Multi-stage Dockerfile with TWO leak vectors:
# 1. ARG value visible in docker history --no-trunc (the RUN line expands it)
# 2. The ARG value is written into /output/app.conf which is COPY'd into final stage
cat > "$BUILD_DIR/Dockerfile" <<DOCKERFILE
# syntax=docker/dockerfile:1
# Stage 1: builder
FROM alpine:3.20 AS builder
ARG BUILD_TOKEN=${SECRET}
RUN mkdir -p /output && \\
    echo "app_config_version=1.0" > /output/app.conf && \\
    echo "feature_flags=enabled" >> /output/app.conf && \\
    echo "build_token=\${BUILD_TOKEN}" >> /output/app.conf

# Stage 2: final image
FROM alpine:3.20
# ARG not re-declared here — won't appear in final stage history
# But the copied file still contains the secret!
COPY --from=builder /output/app.conf /etc/app.conf
RUN apk add --no-cache curl ca-certificates
LABEL org.opencontainers.image.description="Production API service"
CMD ["sh", "-c", "echo Service starting && sleep 3600"]
DOCKERFILE

echo "    Building image ${IMAGE} with leaked ARG..."
docker build \
  --no-cache \
  -t "$IMAGE" \
  --build-arg "BUILD_TOKEN=${SECRET}" \
  "$BUILD_DIR/" --quiet

echo ""
echo "==> Scenario ready."
echo ""
echo "    Image           : ${IMAGE}"
echo "    Leaked via      : (1) docker history --no-trunc, (2) file content in /etc/app.conf"
echo ""
echo "    Investigation paths:"
echo "      docker history --no-trunc ${IMAGE}"
echo "      docker run --rm ${IMAGE} cat /etc/app.conf"
echo "      docker save ${IMAGE} -o /tmp/leaked.tar && tar xf /tmp/leaked.tar -C /tmp/leaked-unpack"
