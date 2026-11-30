#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-runc"
IMAGE="ubuntu:24.04"

echo "==> Setting up challenge: 18-runc-from-scratch"

if ! command -v docker >/dev/null 2>&1; then
  echo "ERROR: docker is not available. Install Docker Desktop and try again." >&2
  exit 1
fi

# Idempotent: remove stale container
docker rm -f "$CONTAINER" 2>/dev/null || true

echo "    Starting privileged container ${CONTAINER}..."
docker run -d \
  --name "$CONTAINER" \
  --privileged \
  --security-opt seccomp=unconfined \
  "$IMAGE" \
  sleep 86400

sleep 1

echo "    Installing runc inside ${CONTAINER}..."
docker exec "$CONTAINER" bash -c '
  export DEBIAN_FRONTEND=noninteractive
  apt-get update -qq
  apt-get install -y -qq runc wget tar 2>/dev/null
'

echo "    Building Alpine rootfs inside ${CONTAINER}..."
# Pull Alpine and export a rootfs into the bundle
docker exec "$CONTAINER" bash -c '
  mkdir -p /bundle/rootfs
  cd /bundle/rootfs

  # Download alpine minirootfs
  ALPINE_VERSION="3.20.3"
  ALPINE_ARCH="x86_64"
  wget -q "https://dl-cdn.alpinelinux.org/alpine/v3.20/releases/${ALPINE_ARCH}/alpine-minirootfs-${ALPINE_VERSION}-${ALPINE_ARCH}.tar.gz" \
    -O /tmp/alpine-rootfs.tar.gz

  tar -xzf /tmp/alpine-rootfs.tar.gz -C /bundle/rootfs
  rm /tmp/alpine-rootfs.tar.gz

  echo "Alpine rootfs extracted."
  ls /bundle/rootfs/bin/sh && echo "  /bin/sh present"
'

echo "    Generating OCI spec (config.json) with runc spec..."
docker exec "$CONTAINER" bash -c '
  cd /bundle
  runc spec
  # Disable terminal (no TTY in background mode)
  sed -i "s/\"terminal\": true/\"terminal\": false/" /bundle/config.json
  echo "config.json generated at /bundle/config.json"
'

echo ""
echo "==> Scenario ready."
echo ""
echo "    Container   : ${CONTAINER}  (privileged, ${IMAGE})"
echo "    Bundle      : /bundle/  inside the container"
echo "    Rootfs      : /bundle/rootfs/"
echo "    Spec        : /bundle/config.json  (runc spec template)"
echo ""
echo "    Your job:"
echo "      docker exec -it ${CONTAINER} bash"
echo "      cd /bundle"
echo "      # Edit config.json — change args to write /dojo-marker:"
echo "        sed -i 's|\"sh\"|\"sh\", \"-c\", \"echo dojo-was-here > /dojo-marker\"|' config.json"
echo "      runc run dojo-payload"
echo "      runc list"
echo ""
echo "    When done:"
echo "      bash courses/course-37-docker-internals/challenges/18-runc-from-scratch/verify.sh"
