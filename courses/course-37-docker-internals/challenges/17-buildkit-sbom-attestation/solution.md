# Solution: BuildKit SBOM Attestation

## Step 1 — Ensure the builder is configured and running

```bash
docker buildx inspect dojo-sbom-builder --bootstrap
```

If the builder is missing, re-run setup.sh.

## Step 2 — Build with SBOM and provenance attestations

The key flags:
- `--sbom=true` — generates an SPDX 2.3 SBOM from the final image layers
- `--provenance=true` — records the full SLSA provenance (source, Dockerfile, build arguments)
- `--push` — required: attestations only appear in the registry index, not in local `docker images`

```bash
docker buildx build \
  --builder dojo-sbom-builder \
  --sbom=true \
  --provenance=true \
  --push \
  -t localhost:5002/dojo/sbom-demo:1.0 \
  /tmp/dojo-sbom/
```

Expected output during build:
```
[+] Building 12.3s (10/10) FINISHED
 => [internal] load build definition from Dockerfile
 => ...
 => exporting attestations
 => pushing manifest for localhost:5002/dojo/sbom-demo:1.0
```

The "exporting attestations" step is what makes this different from a normal build.

## Step 3 — Inspect the OCI index

```bash
docker buildx imagetools inspect localhost:5002/dojo/sbom-demo:1.0
```

Expected output (abbreviated):
```
Name:      localhost:5002/dojo/sbom-demo:1.0
MediaType: application/vnd.oci.image.index.v1+json
Digest:    sha256:...

Manifests:
  Name:        localhost:5002/dojo/sbom-demo:1.0@sha256:...
  MediaType:   application/vnd.oci.image.manifest.v1+json
  Platform:    linux/amd64

  Name:        localhost:5002/dojo/sbom-demo:1.0@sha256:...  <--- ATTESTATION
  MediaType:   application/vnd.oci.image.manifest.v1+json
  Annotations:
    vnd.docker.reference.digest: sha256:...
    vnd.docker.reference.type:   attestation-manifest         <--- KEY FIELD
```

The second manifest is the attestation. It contains references to the SBOM and provenance blobs.

## Step 4 — Inspect the SBOM content

```bash
# Extract the full JSON (includes manifest and all layer data)
docker buildx imagetools inspect localhost:5002/dojo/sbom-demo:1.0 \
  --format '{{json .}}'
```

Look for `"mediaType":"application/vnd.in-toto+json"` — that's the attestation layer. Inside it, find the SPDX document with `"SPDXVersion":"SPDX-2.3"` and all packages listed.

```bash
# More targeted: get the attestation content
docker buildx imagetools inspect localhost:5002/dojo/sbom-demo:1.0 \
  --format '{{json .}}' | python3 -c "
import sys,json
d=json.load(sys.stdin)
for m in d.get('manifests',[]):
  anns=m.get('annotations',{})
  if 'attestation-manifest' in anns.get('vnd.docker.reference.type',''):
    print('Found attestation:', m['digest'])
"
```

## Run the verifier

```bash
bash courses/course-37-docker-internals/challenges/17-buildkit-sbom-attestation/verify.sh
```

**Flag:** `KUBE{sbom_attestation_proves_provenance}`

---

## Why --push is required

This is a common pitfall. With `--load` (default for local builds), Docker only loads the primary image manifest into the local daemon. Attestation manifests are part of the OCI *index* — a multi-manifest structure that only exists in a registry. `--load` doesn't create an index; it just loads the platform-specific image directly.

```
Registry (OCI index):                    Local daemon (--load):
┌─────────────────────────┐             ┌──────────────────────┐
│ index manifest           │             │ single image manifest │
│  ├── linux/amd64 image   │             │  (no attestations)   │
│  ├── linux/arm64 image   │             └──────────────────────┘
│  └── attestation manifest│
└─────────────────────────┘
```

The attestation lives in the OCI index, so you must push to a registry.

---

## Attacker's View

SBOM attestations are defense against supply chain attacks:

1. **Dependency confusion**: An SBOM shows exactly which packages were used. Automated tooling (Trivy, Grype) can check every package against CVE databases before the image is deployed.

2. **Tampered base images**: The provenance attestation records the exact base image digest used. If the base image was replaced after build, the provenance digest won't match.

3. **Buildtime secret leakage**: The SBOM lists build-time dependencies. If a secret was accidentally baked in as a dependency (via a compromised package), it shows up here.

---

## Hardening Preview

**Complete supply chain security pipeline:**

```bash
# 1. Build with attestations
docker buildx build --sbom=true --provenance=true --push -t registry/app:v1 .

# 2. Sign the image
cosign sign registry/app:v1

# 3. Scan the SBOM for vulnerabilities
trivy image --format spdx-json registry/app:v1 | grype

# 4. Enforce in Kubernetes (Kyverno policy)
# - require images to have cosign signature
# - require SBOM attestation present
# - block if any CRITICAL CVE in SBOM
```
