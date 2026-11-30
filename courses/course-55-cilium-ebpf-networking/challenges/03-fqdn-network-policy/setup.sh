#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-cilium"

echo "==> Setting up: FQDN-Based Egress Policy"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Client pod that will use FQDN egress policy
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: fqdn-client
  namespace: dojo-cilium
  labels:
    app: fqdn-client
    tier: client
spec:
  containers:
  - name: curl
    image: curlimages/curl:8.11.1
    command: ["sleep", "3600"]
  restartPolicy: Always
EOF

# Base policy: allow DNS, deny all other egress
# Learner must add an egress rule for toFQDNs
kubectl apply -f - << 'EOF'
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: fqdn-base-dns-allow
  namespace: dojo-cilium
spec:
  endpointSelector:
    matchLabels:
      app: fqdn-client
  egress:
  - toEndpoints:
    - matchLabels:
        k8s:io.kubernetes.pod.namespace: kube-system
        k8s-app: kube-dns
    toPorts:
    - ports:
      - port: "53"
        protocol: UDP
      - port: "53"
        protocol: TCP
EOF

echo ""
echo "==> Waiting for client pod..."
kubectl wait --for=condition=Ready pod/fqdn-client -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete."
echo ""
echo "    Currently, only DNS is allowed from fqdn-client."
echo "    Try: kubectl exec -n dojo-cilium fqdn-client -- curl -sk https://example.com"
echo "    It should time out (no FQDN egress rule yet)."
echo ""
echo "    Your task: create CiliumNetworkPolicy 'fqdn-allow-example' with toFQDNs: [{matchName: 'example.com'}]"
echo "    Then run: bash verify.sh"
