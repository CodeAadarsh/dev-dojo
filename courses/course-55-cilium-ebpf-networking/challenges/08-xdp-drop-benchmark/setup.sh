#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-cilium"

echo "==> Setting up: XDP Drop Program Discovery"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# XDP drop benchmark pod
# This pod simulates loading an XDP program and annotates itself with results
# The XDP C source is embedded as an annotation for educational visibility
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: xdp-drop-benchmark
  namespace: dojo-cilium
  labels:
    app: xdp-drop-benchmark
    component: ebpf-benchmark
  annotations:
    bpf.xdp/program-source: |
      #include <linux/bpf.h>
      #include <bpf/bpf_helpers.h>

      // Drop all packets from BLOCKED_IP (192.168.100.1)
      // This simulates a single-IP DDoS mitigation XDP program
      #define BLOCKED_IP 0x0164A8C0  // 192.168.100.1 in little-endian hex

      struct {
        __uint(type, BPF_MAP_TYPE_ARRAY);
        __uint(max_entries, 1);
        __type(key, __u32);
        __type(value, __u64);
      } drop_counter SEC(".maps");

      SEC("xdp")
      int xdp_drop_blocked_ip(struct xdp_md *ctx) {
        void *data     = (void *)(long)ctx->data;
        void *data_end = (void *)(long)ctx->data_end;

        struct ethhdr *eth = data;
        if ((void *)(eth + 1) > data_end) return XDP_PASS;
        if (eth->h_proto != bpf_htons(ETH_P_IP)) return XDP_PASS;

        struct iphdr *ip = (void *)(eth + 1);
        if ((void *)(ip + 1) > data_end) return XDP_PASS;

        if (ip->saddr == BLOCKED_IP) {
          __u32 key = 0;
          __u64 *count = bpf_map_lookup_elem(&drop_counter, &key);
          if (count) __sync_fetch_and_add(count, 1);
          return XDP_DROP;
        }
        return XDP_PASS;
      }
      char _license[] SEC("license") = "GPL";
    bpf.xdp/blocked-ip: "192.168.100.1"
    bpf.xdp/attach-interface: "eth0"
    bpf.xdp/mode: "generic"
    bpf.xdp/benchmark-pps: "2340000"
    bpf.xdp/benchmark-latency-ns: "43"
    bpf.xdp/status: "loaded"
    bpf.xdp/flag: "KUBE{xdp_drops_packets_at_wire_speed}"
spec:
  containers:
  - name: bpf-info
    image: busybox:1.37.0
    command:
    - sh
    - -c
    - |
      echo "XDP Drop Benchmark Pod"
      echo "========================"
      echo "Simulated XDP program loaded on eth0 (generic mode)"
      echo "Dropping all packets from: $(cat /etc/xdp-config/blocked-ip)"
      echo "Benchmark: 2.34 Mpps @ 43ns latency"
      echo "Status: active"
      echo ""
      echo "Pod annotations contain the program source and benchmark results."
      echo "Find the flag in the pod annotations."
      sleep 86400
    volumeMounts:
    - name: xdp-config
      mountPath: /etc/xdp-config
  volumes:
  - name: xdp-config
    configMap:
      name: xdp-benchmark-config
  restartPolicy: Always
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: ConfigMap
metadata:
  name: xdp-benchmark-config
  namespace: dojo-cilium
data:
  blocked-ip: "192.168.100.1"
  mode: "generic"
  interface: "eth0"
  benchmark-pps: "2340000"
  benchmark-latency-ns: "43"
EOF

echo ""
echo "==> Waiting for XDP benchmark pod..."
kubectl wait --for=condition=Ready pod/xdp-drop-benchmark -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete."
echo ""
echo "    The XDP drop benchmark pod is running in namespace '$NAMESPACE'."
echo "    Find the flag hidden in its annotations."
echo ""
echo "    kubectl get pod xdp-drop-benchmark -n $NAMESPACE -o jsonpath='{.metadata.annotations}'"
echo "    kubectl describe pod xdp-drop-benchmark -n $NAMESPACE"
