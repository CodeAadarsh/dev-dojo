# Image Layer Forensics

A developer pushed a service image to your company's registry. During a security audit, the reviewer noticed the Dockerfile contained:

```dockerfile
RUN echo "DB_PASSWORD=s3cr3t-prod-pass" > /root/.env
# ... several layers later ...
RUN rm /root/.env
```

"But I deleted it!" the developer insists. You have to show them why that doesn't work.

---

## Background: How Docker Image Layers Work

A Docker image is a stack of read-only layers. Each `RUN`, `COPY`, or `ADD` instruction adds a new layer. OverlayFS (or another union filesystem) merges them at runtime.

```
  Layer 3 (top)   RUN rm /root/.env         ← adds a "whiteout" file
  Layer 2         RUN install packages
  Layer 1         RUN echo "DB_PASSWORD=..." > /root/.env   ← still here!
  Layer 0         FROM alpine:3.20
```

When you delete a file in a Dockerfile `RUN` command, the deletion is recorded as a **whiteout** in the new layer — a special empty file named `.wh.<filename>` (OCI) or `<filename>` with a specific xattr (overlay). The original file in the lower layer is **not modified**. The OverlayFS driver hides it at runtime by applying the whiteout.

But the original layer blob is unchanged on disk. If you export the image (`docker save`), every layer's contents are preserved as separate tar archives.

---

## The Layer Stack Visualized

```
docker run → OverlayFS merges all layers:
┌──────────────────────────────────────────────┐
│ Layer 3: .wh.env  (whiteout — hides /root/.env) │  ← runtime: file hidden
│ Layer 2: /usr/bin/app  /lib/*.so               │
│ Layer 1: /root/.env  "DB_PASSWORD=s3cr3t"       │  ← forensics: still there!
│ Layer 0: alpine base                            │
└──────────────────────────────────────────────┘
```

At runtime, you `cat /root/.env` and get "No such file." But the bytes are still in Layer 1's tar archive.

---

## docker save — The Forensics Tool

`docker save` exports an image as a tar archive containing:

```
image.tar
├── manifest.json          ← list of layer tar paths in order
├── <image-id>.json        ← image config (env, cmd, entrypoint, layer digests)
└── <layer-digest>/
    └── layer.tar          ← the actual layer content (files added in that layer)
        ├── root/
        │   └── .env       ← SECRET IS HERE in Layer 1's tar
        └── ...
```

Each `layer.tar` is an independent tar archive containing only the files **added** in that layer. Layer 1's tar contains `/root/.env`. Layer 3's tar contains `root/.wh.env` (the whiteout). Knowing which is which requires reading `manifest.json`.

---

## The Scenario

An image named `dojo-forensics:latest` has been built. It contains:
- Layer 1: a "credential" written to `/root/.credentials`
- Layer 2: an application installed
- Layer 3: `rm /root/.credentials` — the "cleanup" that doesn't actually clean anything

Your job: **extract the credential from the image layer without running the container**.

---

## Mission

Find the flag (a credential string) hidden in an early layer of `dojo-forensics:latest`.

This is a **discovery** challenge — the flag lives in the image layer blobs. No verify.sh.

---

## Extraction Paths

**Path A — docker save + manual unpacking:**
```bash
docker save dojo-forensics:latest -o /tmp/forensics.tar
mkdir -p /tmp/forensics-unpack
tar -xf /tmp/forensics.tar -C /tmp/forensics-unpack
cat /tmp/forensics-unpack/manifest.json
# → shows layers in order, e.g. ["sha256:<digest>/layer.tar", ...]
# → first real layer (index 1 or 2) contains the secret
tar -xOf /tmp/forensics-unpack/<layer-digest>/layer.tar root/.credentials
# or:
tar -tf /tmp/forensics-unpack/<layer-digest>/layer.tar | grep credentials
tar -xOf /tmp/forensics-unpack/<layer-digest>/layer.tar root/.credentials
```

**Path B — dive (if installed):**
```bash
brew install dive
dive dojo-forensics:latest
# Navigate layers; see files added per layer
# Layer 1 shows /root/.credentials
```

**Path C — docker history + manual:**
```bash
docker history dojo-forensics:latest
# Shows each layer and its command
# Identify the layer that added /root/.credentials
docker inspect dojo-forensics:latest
# Shows RootFS.Layers — the ordered list of layer digests
```

---

## Why Deletion Doesn't Remove Layers

This is a fundamental property of copy-on-write filesystems:

- **Immutable layers**: once a layer is built, it's content-addressed and never modified
- **Whiteouts are additions**: deleting a file means *adding a whiteout file* in a new layer
- **Registry stores all layers**: the registry keeps every layer independently; none is garbage collected until all images referencing it are deleted

The only way to truly remove a secret from an image is to **rebuild from scratch without the secret ever being added** — typically using multi-stage builds or build secrets.

---

## The Security Implication

This is one of the most common container security vulnerabilities in the wild:

1. Developer adds a secret for a build step: `RUN echo API_KEY=abc123 > /tmp/key`
2. Developer "cleans up": `RUN rm /tmp/key`
3. Image is pushed to registry
4. Attacker with registry pull access runs `docker save` and reads the secret

The correct approach: use `RUN --mount=type=secret` (BuildKit build secrets) which never writes the secret to any layer.

```dockerfile
# WRONG: secret in layer even after rm
RUN echo "$MY_SECRET" > /tmp/secret && use-it && rm /tmp/secret

# RIGHT: secret never written to any layer
RUN --mount=type=secret,id=mysecret \
    MY_SECRET=$(cat /run/secrets/mysecret) && use-it
```
