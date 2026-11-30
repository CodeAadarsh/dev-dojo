#!/usr/bin/env bash
# Verifier for challenge 07-build-a-lean-image.
# Builds the Docker image, checks size <= 180MB, verifies /health responds.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-41/07-build-a-lean-image"
FLAG='KUBE{layered_jlink_shrinks_the_image}'
IMAGE_TAG='dojo-lean-verify'
CONTAINER_NAME='dojo-lean-test'
PORT=8099

fail() { echo "✗ $1"; exit 1; }

command -v docker >/dev/null 2>&1 || fail "Docker not found — install Docker first"
command -v mvn >/dev/null 2>&1    || fail "Maven not found — install it first"
command -v curl >/dev/null 2>&1   || fail "curl not found"
[ -d "$WORK" ]                    || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/Dockerfile" ]         || fail "Dockerfile not found in $WORK — run setup.sh first"
[ -f "$WORK/pom.xml" ]            || fail "pom.xml not found — run setup.sh first"

cleanup() {
  docker stop "$CONTAINER_NAME" 2>/dev/null || true
  docker rm   "$CONTAINER_NAME" 2>/dev/null || true
  docker rmi  "$IMAGE_TAG"      2>/dev/null || true
}
trap cleanup EXIT

cd "$WORK"

echo "→ Building JAR..."
mvn -q package -DskipTests 2>&1 || fail "Maven build failed — run: cd $WORK && mvn package -DskipTests"

echo "→ Building Docker image (this may take a few minutes on first run)..."
docker build -t "$IMAGE_TAG" -f Dockerfile . 2>&1 || fail "Docker build failed — check your Dockerfile"

echo "→ Checking image size..."
SIZE_BYTES=$(docker inspect "$IMAGE_TAG" --format '{{.Size}}')
SIZE_MB=$((SIZE_BYTES / 1048576))
echo "   Image size: ${SIZE_MB}MB"
[ "$SIZE_MB" -le 180 ] || fail "Image is ${SIZE_MB}MB — must be <= 180MB. Hint: use eclipse-temurin:21-jre-alpine (not jdk) and layered JAR extraction."

echo "→ Starting container on port $PORT..."
docker run -d --rm -p "${PORT}:8080" --name "$CONTAINER_NAME" "$IMAGE_TAG" >/dev/null

echo "→ Waiting for app to start (up to 30s)..."
STARTED=0
for i in $(seq 1 30); do
  if curl -sf "http://localhost:${PORT}/health" >/dev/null 2>&1; then
    STARTED=1
    break
  fi
  sleep 1
done
[ "$STARTED" -eq 1 ] || fail "App did not start within 30 seconds on port $PORT — check: docker logs $CONTAINER_NAME"

echo "→ Checking /health response..."
HEALTH=$(curl -sf "http://localhost:${PORT}/health" 2>&1) || fail "GET /health failed"
echo "$HEALTH" | grep -q "UP" || fail "/health response did not contain 'UP'. Got: $HEALTH"

echo
echo "All checks passed:"
echo "  Image size : ${SIZE_MB}MB (≤ 180MB)"
echo "  /health    : $HEALTH"
echo
echo "Submit this flag in the platform:"
echo
echo "    $FLAG"
