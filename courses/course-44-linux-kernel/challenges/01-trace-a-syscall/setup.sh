#!/usr/bin/env bash
set -euo pipefail

echo "=== Challenge 01: Trace a Syscall ==="
echo ""

# Stop and remove any existing container
docker rm -f dojo-kernel-syscall 2>/dev/null || true

# Launch the privileged Ubuntu 24.04 container
echo "[1/4] Launching container dojo-kernel-syscall..."
docker run -d --privileged --name dojo-kernel-syscall ubuntu:24.04 sleep infinity

# Install strace
echo "[2/4] Installing strace..."
docker exec dojo-kernel-syscall bash -c "apt-get update -qq && apt-get install -y -qq strace 2>/dev/null"

# Create the mystery binary inside the container
echo "[3/4] Planting mystery binary..."
docker exec dojo-kernel-syscall bash -c "mkdir -p /proc/kernel/secrets"

docker exec dojo-kernel-syscall bash -c "cat > /opt/mystery << 'MYSTERY_EOF'
#!/usr/bin/env bash
# Noise: open some real, boring files
cat /etc/hostname > /dev/null 2>&1
cat /proc/version > /dev/null 2>&1
cat /etc/os-release > /dev/null 2>&1

# The interesting one — this path contains the flag
cat /proc/kernel/secrets/the_flag_is_KUBE{strace_reveals_every_syscall} 2>/dev/null || true

echo 'Access denied. The file exists in another dimension.'
MYSTERY_EOF"

docker exec dojo-kernel-syscall chmod +x /opt/mystery

echo "[4/4] Setup complete."
echo ""
echo "========================================================"
echo " Challenge: Trace a Syscall"
echo "========================================================"
echo ""
echo " Enter the container:"
echo "   docker exec -it dojo-kernel-syscall bash"
echo ""
echo " Inside the container:"
echo "   Run the mystery binary:  /opt/mystery"
echo "   Then trace it:           strace -e trace=openat /opt/mystery"
echo ""
echo " The flag is hidden in a file path the binary tries to open."
echo "========================================================"
