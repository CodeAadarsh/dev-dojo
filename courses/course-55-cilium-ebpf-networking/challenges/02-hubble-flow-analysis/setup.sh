#!/usr/bin/env bash
set -euo pipefail

NAMESPACE="dojo-cilium"

echo "==> Setting up: Hubble Flow Analysis"

kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# Receiver pod
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: hubble-receiver
  namespace: dojo-cilium
  labels:
    app: hubble-receiver
    tier: receiver
spec:
  containers:
  - name: nc
    image: busybox:1.37.0
    command: ["sh", "-c", "while true; do nc -lk -p 9000 -e echo pong; done"]
    ports:
    - containerPort: 9000
  restartPolicy: Always
EOF

kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Service
metadata:
  name: hubble-receiver
  namespace: dojo-cilium
spec:
  selector:
    app: hubble-receiver
  ports:
  - port: 9000
    targetPort: 9000
    protocol: TCP
EOF

# Sender pod — continuously tries to reach receiver
kubectl apply -f - << 'EOF'
apiVersion: v1
kind: Pod
metadata:
  name: hubble-sender
  namespace: dojo-cilium
  labels:
    app: hubble-sender
    tier: sender
spec:
  containers:
  - name: curl
    image: busybox:1.37.0
    command: ["sh", "-c", "while true; do nc -z hubble-receiver 9000 || true; sleep 2; done"]
  restartPolicy: Always
EOF

# Network policy that DROPS sender → receiver traffic
kubectl apply -f - << 'EOF'
apiVersion: "cilium.io/v2"
kind: CiliumNetworkPolicy
metadata:
  name: drop-sender-to-receiver
  namespace: dojo-cilium
spec:
  endpointSelector:
    matchLabels:
      app: hubble-receiver
  ingress:
  - fromEndpoints:
    - matchLabels:
        app: allow-only-this-label-does-not-exist
    toPorts:
    - ports:
      - port: "9000"
        protocol: TCP
EOF

echo ""
echo "==> Waiting for pods..."
kubectl wait --for=condition=Ready pod/hubble-receiver -n "$NAMESPACE" --timeout=120s
kubectl wait --for=condition=Ready pod/hubble-sender -n "$NAMESPACE" --timeout=120s

echo ""
echo "==> Setup complete. Traffic is flowing (and being dropped)."
echo ""
echo "    1. Enable Hubble if needed: cilium hubble enable"
echo "    2. Port-forward relay:  kubectl -n kube-system port-forward svc/hubble-relay 4245:443 &"
echo "    3. Watch dropped flows: hubble observe --verdict DROPPED --namespace dojo-cilium --server localhost:4245"
echo "    4. Identify source and destination pod names"
echo "    5. Create the ConfigMap and run verify.sh"
