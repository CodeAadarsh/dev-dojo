# Solution — Challenge 06: Netns Veth Wiring

## Step 1: Enter the container

```bash
docker exec -it dojo-kernel-netns bash
```

## Step 2: Read the mission

```bash
cat /root/MISSION.txt
```

## Step 3: Confirm the namespaces exist

```bash
ip netns list
# dojo-ns-beta
# dojo-ns-alpha
```

## Step 4: Create the veth pair

```bash
ip link add veth-alpha type veth peer name veth-beta
```

Verify both interfaces are now in the host namespace:

```bash
ip link show type veth
# veth-beta@veth-alpha: ...
# veth-alpha@veth-beta: ...
```

## Step 5: Move each end into its namespace

```bash
ip link set veth-alpha netns dojo-ns-alpha
ip link set veth-beta netns dojo-ns-beta
```

After this, neither interface is visible in the host namespace. Verify:

```bash
ip netns exec dojo-ns-alpha ip link show
# lo: ...
# veth-alpha@if<N>: <BROADCAST,MULTICAST> mtu 1500 ...
```

## Step 6: Assign IP addresses

```bash
ip netns exec dojo-ns-alpha ip addr add 10.44.1.1/24 dev veth-alpha
ip netns exec dojo-ns-beta  ip addr add 10.44.1.2/24 dev veth-beta
```

## Step 7: Bring interfaces up

```bash
ip netns exec dojo-ns-alpha ip link set veth-alpha up
ip netns exec dojo-ns-beta  ip link set veth-beta up
ip netns exec dojo-ns-alpha ip link set lo up
ip netns exec dojo-ns-beta  ip link set lo up
```

## Step 8: Verify connectivity

```bash
ip netns exec dojo-ns-alpha ping -c 2 10.44.1.2
```

Expected output:
```
PING 10.44.1.2 (10.44.1.2) 56(84) bytes of data.
64 bytes from 10.44.1.2: icmp_seq=1 ttl=64 time=0.065 ms
64 bytes from 10.44.1.2: icmp_seq=2 ttl=64 time=0.051 ms

--- 10.44.1.2 ping statistics ---
2 packets transmitted, 2 received, 0% packet loss
```

## Step 9: Exit and run verify.sh

```bash
exit
```

From the host:

```bash
bash verify.sh
```

Output:
```
[*] Verifying challenge 06: Netns Veth Wiring...
[OK] Both namespaces exist
[OK] veth interface found in dojo-ns-alpha
[OK] veth interface found in dojo-ns-beta
[OK] dojo-ns-alpha has IP: 10.44.1.1
[OK] dojo-ns-beta has IP: 10.44.1.2
[OK] dojo-ns-alpha can ping dojo-ns-beta (10.44.1.2)

All checks passed!
Flag: KUBE{veth_pair_bridges_two_worlds}
```
