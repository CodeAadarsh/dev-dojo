#!/usr/bin/env bash
set -euo pipefail

REGISTRY_NAME="dojo-sbom-registry"
REGISTRY_PORT="5002"
BUILDER_NAME="dojo-sbom-builder"
WORK_DIR="/tmp/dojo-sbom"

echo "==> Setting up challenge: 17-buildkit-sbom-attestation"

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker is not available. Install Docker Desktop and try again." >&2
  exit 1
fi

# Start a local registry (idempotent)
if docker ps --format '{{.Names}}' | grep -q "^${REGISTRY_NAME}$"; then
  echo "    Registry ${REGISTRY_NAME} already running."
else
  echo "    Starting local registry on port ${REGISTRY_PORT}..."
  docker rm -f "$REGISTRY_NAME" 2>/dev/null || true
  docker run -d \
    -p "${REGISTRY_PORT}:5000" \
    --name "$REGISTRY_NAME" \
    registry:2.8.3
  sleep 2
fi

# Create build context
rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/Dockerfile" <<'EOF'
FROM alpine:3.20
RUN apk add --no-cache curl ca-certificates
LABEL org.opencontainers.image.source="https://github.com/kube-dojo/sbom-demo"
LABEL org.opencontainers.image.description="SBOM attestation challenge image"
WORKDIR /app
COPY app.sh /app/app.sh
RUN chmod +x /app/app.sh
CMD ["/app/app.sh"]
EOF

cat > "$WORK_DIR/app.sh" <<'EOF'
#!/bin/sh
echo "dojo-sbom-demo running"
sleep 3600
EOF

# Configure insecure registry for localhost
# BuildKit builder must allow pushing to insecure registry
CONFIG_FILE="/tmp/dojo-sbom-buildkitd.toml"
cat > "$CONFIG_FILE" <<'EOF'
[registry."localhost:5002"]
  http = true
  insecure = true
EOF

# Create a buildx builder with the insecure registry config (idempotent)
if docker buildx ls | grep -q "$BUILDER_NAME"; then
  echo "    Builder ${BUILDER_NAME} already exists."
else
  echo "    Creating buildx builder ${BUILDER_NAME}..."
  docker buildx create \
    --name "$BUILDER_NAME" \
    --driver docker-container \
    --config "$CONFIG_FILE" \
    --use
fi

docker buildx inspect "$BUILDER_NAME" --bootstrap > /dev/null 2>&1 || true

echo ""
echo "==> Scenario ready."
echo ""
echo "    Registry    : localhost:${REGISTRY_PORT}"
echo "    Build dir   : ${WORK_DIR}"
echo "    Builder     : ${BUILDER_NAME}"
echo ""
echo "    Your job:"
echo "      docker buildx build \\"
echo "        --builder ${BUILDER_NAME} \\"
echo "        --sbom=true \\"
echo "        --provenance=true \\"
echo "        --push \\"
echo "        -t localhost:${REGISTRY_PORT}/dojo/sbom-demo:1.0 \\"
echo "        ${WORK_DIR}/"
echo ""
echo "    Then inspect the result:"
echo "      docker buildx imagetools inspect localhost:${REGISTRY_PORT}/dojo/sbom-demo:1.0"
echo ""
echo "    When done:"
echo "      bash courses/course-37-docker-internals/challenges/17-buildkit-sbom-attestation/verify.sh"
