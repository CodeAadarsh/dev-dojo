#!/usr/bin/env bash
set -uo pipefail

CONTAINER="dojo-kernel-netns"

fail() {
  echo "[FAIL] $1"
  exit 1
}

echo "[*] Verifying challenge 06: Netns Veth Wiring..."

# Check container is running
docker inspect -f '{{.State.Running}}' "$CONTAINER" 2>/dev/null | grep -q true \
  || fail "Container $CONTAINER is not running. Run setup.sh first."

# Check both namespaces exist
NS_LIST=$(docker exec "$CONTAINER" ip netns list 2>/dev/null || true)
echo "$NS_LIST" | grep -q "dojo-ns-alpha" \
  || fail "Network namespace dojo-ns-alpha does not exist"
echo "$NS_LIST" | grep -q "dojo-ns-beta" \
  || fail "Network namespace dojo-ns-beta does not exist"
echo "[OK] Both namespaces exist"

# Check a veth interface exists in dojo-ns-alpha
VETH_CHECK=$(docker exec "$CONTAINER" bash -c "ip netns exec dojo-ns-alpha ip link show type veth 2>/dev/null" || true)
[ -n "$VETH_CHECK" ] \
  || fail "No veth interface found in dojo-ns-alpha. Create a veth pair and move one end into the namespace."
echo "[OK] veth interface found in dojo-ns-alpha"

# Check a veth interface exists in dojo-ns-beta
VETH_CHECK_B=$(docker exec "$CONTAINER" bash -c "ip netns exec dojo-ns-beta ip link show type veth 2>/dev/null" || true)
[ -n "$VETH_CHECK_B" ] \
  || fail "No veth interface found in dojo-ns-beta. Move the other veth end into dojo-ns-beta."
echo "[OK] veth interface found in dojo-ns-beta"

# Get IP in dojo-ns-alpha
ALPHA_IP=$(docker exec "$CONTAINER" bash -c "ip netns exec dojo-ns-alpha ip addr show | grep 'inet ' | awk '{print \$2}' | cut -d/ -f1 | head -1" 2>/dev/null || true)
[ -n "$ALPHA_IP" ] \
  || fail "No IP address assigned in dojo-ns-alpha. Use: ip netns exec dojo-ns-alpha ip addr add 10.44.1.1/24 dev veth-alpha"
echo "[OK] dojo-ns-alpha has IP: $ALPHA_IP"

# Get IP in dojo-ns-beta (exclude loopback)
BETA_IP=$(docker exec "$CONTAINER" bash -c "ip netns exec dojo-ns-beta ip addr show | grep 'inet ' | awk '{print \$2}' | cut -d/ -f1 | grep -v '127.0.0.1' | head -1" 2>/dev/null || true)
[ -n "$BETA_IP" ] \
  || fail "No IP address assigned in dojo-ns-beta. Use: ip netns exec dojo-ns-beta ip addr add 10.44.1.2/24 dev veth-beta"
echo "[OK] dojo-ns-beta has IP: $BETA_IP"

# Test ping from alpha to beta
docker exec "$CONTAINER" bash -c "ip netns exec dojo-ns-alpha ping -c 2 -W 2 $BETA_IP > /dev/null 2>&1" \
  || fail "Ping from dojo-ns-alpha to dojo-ns-beta ($BETA_IP) failed. Check that both interfaces are UP and IPs are on the same /24 subnet."
echo "[OK] dojo-ns-alpha can ping dojo-ns-beta ($BETA_IP)"

echo ""
echo "All checks passed!"
echo "Flag: KUBE{veth_pair_bridges_two_worlds}"
