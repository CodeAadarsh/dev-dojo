#!/usr/bin/env bash
set -uo pipefail

REGISTRY_PORT="5002"
IMAGE="localhost:${REGISTRY_PORT}/dojo/sbom-demo:1.0"
FLAG="KUBE{sbom_attestation_proves_provenance}"

fail() {
  echo "FAIL: $1" >&2
  exit 1
}

echo "==> Verifying: 17-buildkit-sbom-attestation"

# Check 1: docker and buildx available
command -v docker >/dev/null 2>&1 || fail "docker is not installed"
docker buildx version >/dev/null 2>&1 || fail "docker buildx is not available"

# Check 2: local registry is reachable
docker pull "localhost:${REGISTRY_PORT}/dojo/sbom-demo:1.0" > /dev/null 2>&1 \
  || fail "Image ${IMAGE} not found in registry. Build and push it first with docker buildx build --sbom=true --provenance=true --push"

echo "    [OK] Image found in registry"

# Check 3: OCI index has an attestation manifest
# docker buildx imagetools inspect outputs a text manifest list
# We look for the attestation-manifest annotation that BuildKit adds
INSPECT_OUTPUT=$(docker buildx imagetools inspect "$IMAGE" 2>/dev/null || echo "")
[ -n "$INSPECT_OUTPUT" ] || fail "Could not inspect image ${IMAGE} — ensure the registry is running and image was pushed"

echo "$INSPECT_OUTPUT" | grep -q "attestation-manifest" \
  || fail "No attestation manifest found. Rebuild with --sbom=true --provenance=true and --push to a registry (not just --load)"

echo "    [OK] Attestation manifest is present in the OCI index"

# Check 4: SBOM predicate type (SPDX) is present
# imagetools inspect --format shows the raw manifest; look for spdx or in-toto
SBOM_CHECK=$(docker buildx imagetools inspect "$IMAGE" --format '{{json .}}' 2>/dev/null | grep -c "spdx\|in-toto\|sbom" || echo "0")
[ "$SBOM_CHECK" -gt 0 ] \
  || fail "SBOM/SPDX data not detected in the attestation. Ensure you used --sbom=true during the build"

echo "    [OK] SBOM (SPDX) data present in attestation"

echo ""
echo "    Flag: ${FLAG}"
