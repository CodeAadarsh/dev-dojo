#!/usr/bin/env bash
set -euo pipefail

IMAGE="dojo-forensics:latest"
BUILD_DIR="/tmp/dojo-forensics-build"

echo "==> Setting up challenge: 19-image-layer-forensics"

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker is not available. Install Docker Desktop and try again." >&2
  exit 1
fi

# Remove existing image (idempotent)
docker rmi -f "$IMAGE" 2>/dev/null || true
rm -rf "$BUILD_DIR"
mkdir -p "$BUILD_DIR"

# Create a Dockerfile that:
# Layer 1 (FROM): alpine base
# Layer 2 (RUN): write the secret to /root/.credentials
# Layer 3 (RUN): install a fake app
# Layer 4 (RUN): "clean up" the credentials (whiteout — doesn't actually remove from layer 2)
# Layer 5 (CMD): run the app
cat > "$BUILD_DIR/Dockerfile" <<'EOF'
FROM alpine:3.20

# Layer: write credentials (this layer is permanent in the image)
RUN mkdir -p /root && \
    echo "KUBE{deleted_layers_never_forget}" > /root/.credentials && \
    echo "DB_HOST=prod-db.internal" >> /root/.credentials && \
    echo "DB_USER=admin" >> /root/.credentials

# Layer: install application dependencies
RUN apk add --no-cache curl ca-certificates

# Layer: "clean up" credentials — adds a whiteout in this layer
# The original layer still contains the secret!
RUN rm -f /root/.credentials

# Layer: add application
COPY app.sh /usr/local/bin/app
RUN chmod +x /usr/local/bin/app

CMD ["/usr/local/bin/app"]
EOF

cat > "$BUILD_DIR/app.sh" <<'EOF'
#!/bin/sh
echo "Service started. Credentials have been cleaned up."
exec sleep 3600
EOF

echo "    Building image ${IMAGE}..."
docker build -t "$IMAGE" "$BUILD_DIR" --quiet

# Verify the image exists and the secret is NOT visible at runtime
echo "    Verifying secret is hidden at runtime..."
RUNTIME_CHECK=$(docker run --rm "$IMAGE" sh -c 'cat /root/.credentials 2>/dev/null || echo "NOT_FOUND"')
if [ "$RUNTIME_CHECK" = "NOT_FOUND" ]; then
  echo "    Confirmed: /root/.credentials is NOT accessible at runtime (whiteout applied)"
else
  echo "    WARNING: credential visible at runtime — rebuild failed"
fi

echo ""
echo "==> Scenario ready."
echo ""
echo "    Image           : ${IMAGE}"
echo "    Runtime state   : /root/.credentials is hidden (whiteout in layer 4)"
echo "    Layer forensics : the secret is in layer 2's tar archive"
echo ""
echo "    Your path:"
echo "      docker save ${IMAGE} -o /tmp/forensics.tar"
echo "      mkdir -p /tmp/forensics-unpack"
echo "      tar -xf /tmp/forensics.tar -C /tmp/forensics-unpack"
echo "      cat /tmp/forensics-unpack/manifest.json"
echo "      # Find each layer, extract layer.tar files, grep for .credentials"
