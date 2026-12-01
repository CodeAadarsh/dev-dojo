# Solution — Toil Automation Script

## rotate_labels.sh

```bash
#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-sre-toil"
NEW_VERSION="new-version"

echo "==> Rotating labels: release-version=${NEW_VERSION} on all worker pods in ${NAMESPACE}"

kubectl label pods \
  -l app=worker \
  -n "${NAMESPACE}" \
  "release-version=${NEW_VERSION}" \
  --overwrite

COUNT=$(kubectl get pods -n "${NAMESPACE}" -l "app=worker,release-version=${NEW_VERSION}" \
  --no-headers | wc -l | tr -d ' ')

echo "==> Done. ${COUNT} pods updated to release-version=${NEW_VERSION}"
```

## Place the Script

```bash
mkdir -p ~/.kube-dojo-work/sre-interview/06-toil-automation-script
# Save the script above
chmod +x ~/.kube-dojo-work/sre-interview/06-toil-automation-script/rotate_labels.sh
bash ~/.kube-dojo-work/sre-interview/06-toil-automation-script/rotate_labels.sh
bash verify.sh
```

## Why This Eliminates Toil

The key `kubectl` flag is `-l app=worker` (label selector) + `--overwrite`. This applies the new label to all matching pods in a single API call, replacing the manual pod-by-pod loop.

For the interview:
- Toil was: 20 min × 15 deploys/month = 5 engineer-hours/month
- After automation: <1 second per deploy, zero manual intervention
- Added to CI pipeline as a post-deploy step: `kubectl label pods -l app=worker release-version=${VERSION} --overwrite -n ${NAMESPACE}`
