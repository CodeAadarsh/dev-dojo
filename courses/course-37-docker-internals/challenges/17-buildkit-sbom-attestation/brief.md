# BuildKit SBOM Attestation

A supply chain attack compromised three popular npm packages last week. Your CISO sent an emergency mandate: *all container images pushed to the registry must include an SBOM (Software Bill of Materials) so we know exactly what's in them.* The DevOps team asks: "How do we even do that?"

The answer is BuildKit attestations — a feature that attaches machine-readable metadata directly into the OCI image index, alongside the image itself.

---

## Background: The Software Supply Chain Problem

When you ship a container image, what exactly is in it? You know your app. You know the base image. But do you know every library, every transitive dependency, every system package, and the exact commit SHA of your Dockerfile that produced it?

An SBOM (Software Bill of Materials) is a formal, structured answer to that question — a machine-readable inventory of every component in an artifact. The NTIA, CISA, and Executive Order 14028 all mandate SBOMs for software delivered to the US federal government.

**Provenance** is the complementary piece: a signed record of *how* the artifact was built — what source, what build system, what parameters, by whom.

---

## BuildKit Attestations: How They Work

Docker BuildKit (the build engine behind `docker buildx build`) can attach two types of attestations directly to the image:

```
OCI Image Index (manifest list)
├── linux/amd64 image manifest   ← your actual image
├── linux/arm64 image manifest
└── attestation manifest         ← NEW: metadata layer
    ├── sbom.json                (SPDX or CycloneDX format)
    └── provenance.json          (SLSA provenance)
```

The attestations are stored as a special manifest with media type `application/vnd.in-toto+json`, referenced from the OCI index with the annotation `vnd.docker.reference.type=attestation-manifest`.

```
  docker buildx build --sbom=true --provenance=true
         │
         ▼ BuildKit resolves all packages in final image
         ▼ Generates SPDX SBOM document
         ▼ Records provenance (git commit, Dockerfile, build args)
         ▼ Attaches both as attestation layers to the OCI index
         │
  docker buildx imagetools inspect <image>
         │
         ▼ Shows the OCI index with attestation manifests listed
```

---

## The Scenario

A Dockerfile has been prepared for you at `/tmp/dojo-sbom/Dockerfile`. You need to:

1. Build it using `docker buildx build` with `--sbom=true` and `--provenance=true`
2. Push to the local registry at `localhost:5002`
3. The verify script will inspect the OCI index and confirm an attestation manifest is attached

---

## Mission

Your task (the exact conditions `verify.sh` checks):

1. **Image exists in registry**: `localhost:5002/dojo/sbom-demo:1.0` must be present
2. **Attestation manifest attached**: `docker buildx imagetools inspect` must show a manifest with annotation `vnd.docker.reference.type=attestation-manifest`
3. **SBOM type present**: the attestation must reference an SBOM in SPDX format

This is a **verifier** challenge — run `verify.sh` when done.

---

## Why SPDX?

SPDX (Software Package Data Exchange) is an ISO standard (ISO/IEC 5962:2021) for communicating SBOM information. Each SPDX document:

- Lists all packages with their name, version, license, download URL, and checksum
- Describes relationships between packages (depends on, generated from, etc.)
- Has a unique document namespace for cross-referencing

BuildKit generates SPDX 2.3 format by default. The resulting JSON is attached as a layer in the attestation manifest with media type `application/vnd.in-toto+json`.

---

## Setup

```bash
bash courses/course-37-docker-internals/challenges/17-buildkit-sbom-attestation/setup.sh
```

After setup:
- Local registry at `localhost:5002`
- Dockerfile at `/tmp/dojo-sbom/Dockerfile`
- A `buildx` builder named `dojo-sbom-builder` is configured

---

## Build Commands

```bash
# Build with attestations and push to local registry
docker buildx build \
  --builder dojo-sbom-builder \
  --sbom=true \
  --provenance=true \
  --push \
  -t localhost:5002/dojo/sbom-demo:1.0 \
  /tmp/dojo-sbom/

# Inspect the result
docker buildx imagetools inspect localhost:5002/dojo/sbom-demo:1.0
```

Look for entries with `mediaType: application/vnd.in-toto+json` and annotations containing `attestation-manifest` in the output.

---

## The verify check

```bash
bash courses/course-37-docker-internals/challenges/17-buildkit-sbom-attestation/verify.sh
```

The verifier checks that your push has an attestation manifest and that it contains SPDX SBOM data.

---

## Hardening Preview

Once you have SBOM attestations in your images, you can:

1. **Policy enforcement**: Use Kyverno or OPA Gatekeeper to reject images without valid attestations
2. **Vulnerability scanning**: Feed the SBOM to Trivy, Grype, or Snyk for dependency CVE scanning without pulling the image
3. **License compliance**: Automated license audits from the SPDX document
4. **Sigstore signing**: Sign the attestation with `cosign` to cryptographically bind the SBOM to your identity

```bash
cosign attest --predicate sbom.spdx.json --type spdxjson <image>
cosign verify-attestation --type spdxjson --certificate-identity ... <image>
```
