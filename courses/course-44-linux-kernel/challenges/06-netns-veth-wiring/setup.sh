#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-kernel-netns"

echo "[*] Stopping and removing existing container if present..."
docker rm -f "$CONTAINER" 2>/dev/null || true

echo "[*] Launching $CONTAINER..."
docker run -d --privileged --name "$CONTAINER" ubuntu:24.04 sleep infinity

echo "[*] Installing iproute2..."
docker exec "$CONTAINER" bash -c "
  apt-get update -qq && apt-get install -y iproute2 iputils-ping -qq
"

echo "[*] Creating network namespaces..."
docker exec "$CONTAINER" bash -c "
  ip netns add dojo-ns-alpha
  ip netns add dojo-ns-beta
"

echo "[*] Writing mission file..."
docker exec "$CONTAINER" bash -c "
cat > /root/MISSION.txt <<'MISSION'
Two network namespaces exist: dojo-ns-alpha and dojo-ns-beta.
Wire them together so that dojo-ns-alpha can ping dojo-ns-beta.

Steps:
  1. Create a veth pair (veth-alpha <-> veth-beta):
       ip link add veth-alpha type veth peer name veth-beta

  2. Move veth-alpha into dojo-ns-alpha:
       ip link set veth-alpha netns dojo-ns-alpha

  3. Move veth-beta into dojo-ns-beta:
       ip link set veth-beta netns dojo-ns-beta

  4. Assign 10.44.1.1/24 to veth-alpha in dojo-ns-alpha:
       ip netns exec dojo-ns-alpha ip addr add 10.44.1.1/24 dev veth-alpha

  5. Assign 10.44.1.2/24 to veth-beta in dojo-ns-beta:
       ip netns exec dojo-ns-beta ip addr add 10.44.1.2/24 dev veth-beta

  6. Bring both interfaces up:
       ip netns exec dojo-ns-alpha ip link set veth-alpha up
       ip netns exec dojo-ns-beta ip link set veth-beta up

  7. Verify connectivity:
       ip netns exec dojo-ns-alpha ping -c 2 10.44.1.2

Useful commands:
  ip netns list                        # list all network namespaces
  ip netns exec <ns> <cmd>             # run command in a namespace
  ip link show                         # show interfaces in current ns
  ip netns exec <ns> ip link show      # show interfaces in given ns
  ip netns exec <ns> ip addr show      # show addresses in given ns

When done, run verify.sh from the host to get the flag.
MISSION
"

echo ""
echo "===== Challenge 06: Netns Veth Wiring ====="
echo "Container: $CONTAINER"
echo ""
echo "Enter the container:"
echo "  docker exec -it $CONTAINER bash"
echo ""
echo "Then read your mission:"
echo "  cat /root/MISSION.txt"
echo ""
echo "When done, run from the host:"
echo "  bash verify.sh"
echo ""
echo "Setup complete."
