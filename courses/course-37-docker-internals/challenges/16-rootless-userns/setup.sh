#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-userns"
IMAGE="ubuntu:24.04"

echo "==> Setting up challenge: 16-rootless-userns"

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
  "$IMAGE" \
  sleep 86400

# Wait for container to be ready
sleep 1

# Inside the container: start a background process in its own user namespace
# --map-root-user maps uid 0 inside the new namespace → uid 65534 (nobody) outside
docker exec "$CONTAINER" bash -c '
  # Ensure unshare and proc are available
  mkdir -p /tmp

  # Launch a process inside a user namespace that writes the flag then sleeps
  unshare --user --map-root-user -- bash -c "
    echo KUBE{root_in_container_is_nobody_on_host} > /tmp/secret
    sleep 86400
  " &
  NS_PID=$!

  # Give it a moment to write the file
  sleep 1

  # Store the PID so the learner can find it
  echo $NS_PID > /tmp/userns-pid
  echo "User-namespace process started, PID=$NS_PID"
'

echo ""
echo "    Container   : ${CONTAINER}  (privileged, running ${IMAGE})"
echo "    Inside it   : a child process is running in its OWN user namespace"
echo "    Hint file   : /tmp/userns-pid inside the container"
echo ""
echo "    Your path:"
echo "      docker exec -it ${CONTAINER} bash"
echo "      cat /tmp/userns-pid               # get the PID"
echo "      cat /proc/<PID>/uid_map           # see the uid mapping"
echo "      cat /tmp/secret                   # read the flag"
