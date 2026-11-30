#!/usr/bin/env bash
set -euo pipefail

CONTAINER="dojo-kernel-ebpf"

echo "[*] Stopping and removing existing container if present..."
docker rm -f "$CONTAINER" 2>/dev/null || true

echo "[*] Launching $CONTAINER with extended privileges..."
docker run -d \
  --privileged \
  --name "$CONTAINER" \
  --security-opt seccomp=unconfined \
  ubuntu:24.04 sleep infinity

echo "[*] Installing bpftrace (this may take a minute)..."
docker exec "$CONTAINER" bash -c "
  apt-get update -qq && apt-get install -y bpftrace -qq
"

echo "[*] Creating workload script..."
docker exec "$CONTAINER" bash -c "
cat > /opt/workload.sh <<'WORKLOAD'
#!/bin/bash
for i in \$(seq 1 5); do
  ls /tmp > /dev/null
  uname -r > /dev/null
  cat /etc/hostname > /dev/null
  hostname > /dev/null
  id > /dev/null
done
WORKLOAD
chmod +x /opt/workload.sh
"

echo "[*] Creating bpftrace template..."
docker exec "$CONTAINER" bash -c "
cat > /opt/template.bt <<'TEMPLATE'
// eBPF syscall counter template
// Count execve calls per process name over 10 seconds
// Fill in the blanks:

tracepoint:syscalls:sys_enter_execve
{
  // Hint: use @counts[comm] to count by process name
  // YOUR CODE HERE
}

interval:s:10
{
  // Hint: print(@counts) then exit()
  // YOUR CODE HERE
}
TEMPLATE
"

echo "[*] Writing mission file..."
docker exec "$CONTAINER" bash -c "
cat > /opt/MISSION.txt <<'MISSION'
Your task: write a bpftrace script that counts execve syscalls per process name.

Place your solution at: /opt/solution.bt

The script must:
  1. Use the tracepoint: tracepoint:syscalls:sys_enter_execve
  2. Count calls per process name using the built-in 'comm' variable
  3. After 10 seconds, print the counts and exit

bpftrace key concepts:
  comm          - name of the current process (string, up to 16 chars)
  pid           - process ID
  @name[key]    - a map (associative array)
  count()       - built-in aggregation function (increments a counter)
  print(@map)   - print a map
  exit()        - exit bpftrace
  interval:s:N  - fires every N seconds

A template is provided at /opt/template.bt to get you started.
Copy it: cp /opt/template.bt /opt/solution.bt
Then edit /opt/solution.bt

To test your solution manually:
  bpftrace /opt/solution.bt &
  bash /opt/workload.sh
  # wait 10 seconds for the interval to fire

When done, run verify.sh from the host.
MISSION
"

echo ""
echo "===== Challenge 08: eBPF Syscall Counter ====="
echo "Container: $CONTAINER"
echo ""
echo "Enter the container:"
echo "  docker exec -it $CONTAINER bash"
echo ""
echo "Then:"
echo "  cat /opt/MISSION.txt"
echo "  cp /opt/template.bt /opt/solution.bt"
echo "  # edit /opt/solution.bt"
echo "  bpftrace /opt/solution.bt"
echo ""
echo "When done, run from the host:"
echo "  bash verify.sh"
echo ""
echo "Setup complete."
