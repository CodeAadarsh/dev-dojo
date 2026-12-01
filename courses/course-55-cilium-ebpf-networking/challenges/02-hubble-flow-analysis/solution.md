# Solution — Hubble Flow Analysis

## Explanation

The setup creates a CiliumNetworkPolicy on `hubble-receiver` that only allows ingress from pods labeled `app=allow-only-this-label-does-not-exist`. Since `hubble-sender` has the label `app=hubble-sender`, all its connection attempts are dropped with reason `POLICY_DENIED`.

Hubble observes every flow that the BPF datapath processes, including drops. The CLI lets you filter by verdict to quickly find the blocked traffic.

## Step-by-Step

```bash
# 1. Make sure Hubble is enabled
kubectl -n kube-system get pods -l app.kubernetes.io/name=hubble-relay
# If not running: cilium hubble enable --wait

# 2. Port-forward Relay
kubectl -n kube-system port-forward svc/hubble-relay 4245:443 &

# 3. Watch all flows in the namespace
hubble observe --namespace dojo-cilium --server localhost:4245

# 4. Filter to only dropped flows
hubble observe --verdict DROPPED --namespace dojo-cilium --server localhost:4245
# Output:
# Nov 30 10:00:01.234  DROPPED    hubble-sender -> hubble-receiver:9000  POLICY_DENIED

# 5. Create the ConfigMap with findings
kubectl create configmap flow-analysis \
  --namespace dojo-cilium \
  --from-literal=dropped-source=hubble-sender \
  --from-literal=dropped-destination=hubble-receiver \
  --dry-run=client -o yaml | kubectl apply -f -

# 6. Run verify.sh
bash verify.sh
```

## Alternative: Direct Agent Socket

If Hubble Relay is not available, connect directly inside the DaemonSet:

```bash
kubectl -n kube-system exec ds/cilium -- \
  hubble observe --namespace dojo-cilium --verdict DROPPED
```

## Why the Drop Occurs

The CiliumNetworkPolicy `drop-sender-to-receiver` has an `ingress` rule that selects a non-existent label as the allowed source. In Cilium's default enforcement mode, once a policy selects an endpoint, only traffic matching an explicit allow rule is permitted. Since `hubble-sender` doesn't match the allow rule, all its traffic is dropped.
