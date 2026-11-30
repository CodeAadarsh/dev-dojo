#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-kernel-mount"

echo "[*] Stopping and removing existing container if present..."
docker rm -f "$CONTAINER" 2>/dev/null || true

echo "[*] Launching $CONTAINER..."
docker run -d --privileged --name "$CONTAINER" ubuntu:24.04 sleep infinity

echo "[*] Setting up mount propagation scenario..."

docker exec "$CONTAINER" bash -c "
  set -euo pipefail

  mkdir -p /opt/private-vol /opt/shared-vol

  mount -t tmpfs tmpfs /opt/private-vol
  mount --make-private /opt/private-vol

  mount -t tmpfs tmpfs /opt/shared-vol
  mount --make-shared /opt/shared-vol

  mkdir -p /opt/shared-vol/secret
  printf 'KUBE{shared_propagation_or_invisible}' > /opt/shared-vol/secret/flag.txt

  cat > /etc/dojo-mount-hint <<'HINT'
A volume was mounted and should propagate to child namespaces, but it's not showing up.
Check /proc/self/mountinfo to understand mount propagation.
One volume uses MS_SHARED (flag there), another uses MS_PRIVATE (flag NOT there).
Find which is which and read the flag from the shared one.

Fields in /proc/self/mountinfo:
  ID parent-ID major:minor root mountpoint mount-options optional-fields - fstype source super-options

Optional fields you care about:
  shared:N   => MS_SHARED (peer group N, bi-directional propagation)
  master:N   => MS_SLAVE  (receives from peer group N, doesn't send back)
  (absent)   => MS_PRIVATE (no propagation at all)
  unbindable => MS_UNBINDABLE (cannot be bind-mounted)

Steps:
  1. cat /proc/self/mountinfo | grep '/opt/'
  2. Find the line with 'shared:' in the optional fields
  3. That line's mountpoint is /opt/shared-vol
  4. cat /opt/shared-vol/secret/flag.txt
HINT
"

echo ""
echo "===== Challenge 05: Mount Propagation Trap ====="
echo "Container: $CONTAINER"
echo ""
echo "Enter the container:"
echo "  docker exec -it $CONTAINER bash"
echo ""
echo "Then:"
echo "  cat /etc/dojo-mount-hint"
echo "  cat /proc/self/mountinfo | grep '/opt/'"
echo "  cat /opt/shared-vol/secret/flag.txt"
echo ""
echo "Setup complete."
