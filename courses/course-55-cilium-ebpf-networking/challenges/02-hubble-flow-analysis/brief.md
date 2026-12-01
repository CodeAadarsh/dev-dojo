# Challenge 02 — Hubble Flow Analysis

## Scenario

The setup script has deployed two pods in `dojo-cilium`:
- `hubble-sender` — labeled `app=hubble-sender`, continuously sends requests to `hubble-receiver`
- `hubble-receiver` — labeled `app=hubble-receiver`, listens on port 9000

A `CiliumNetworkPolicy` has been applied that **drops** some of these flows. Your job is to use the Hubble CLI to identify which flows are being dropped, then write the source pod name and destination pod name to a ConfigMap.

## What You'll Learn

- Port-forwarding to Hubble Relay for CLI access
- Filtering flows by verdict, namespace, and pod
- Identifying drop reasons from flow events
- Programmatic Hubble output via `--output json`

## Setup

```bash
bash setup.sh
```

Setup deploys:
- `hubble-sender` and `hubble-receiver` pods
- A restrictive CiliumNetworkPolicy that drops certain flows
- A traffic generator job that runs for the duration of the challenge

## Task

1. Port-forward to Hubble Relay: `kubectl -n kube-system port-forward svc/hubble-relay 4245:443 &`
2. Watch flows in `dojo-cilium`: `hubble observe --namespace dojo-cilium --server localhost:4245`
3. Filter dropped flows: `hubble observe --verdict DROPPED --namespace dojo-cilium`
4. Identify the source pod name and destination pod name of the dropped flows
5. Write your findings to a ConfigMap named `flow-analysis` in `dojo-cilium`:

```bash
kubectl create configmap flow-analysis \
  --namespace dojo-cilium \
  --from-literal=dropped-source=<source-pod-name> \
  --from-literal=dropped-destination=<destination-pod-name> \
  --dry-run=client -o yaml | kubectl apply -f -
```

6. Run `verify.sh`

## Hint on Hubble Port-Forward

If Hubble Relay is not running, check:
```bash
kubectl -n kube-system get pods -l app.kubernetes.io/name=hubble-relay
cilium hubble enable   # if not enabled
```

Alternatively, connect directly to the agent socket on a node:
```bash
kubectl -n kube-system exec ds/cilium -- hubble observe --namespace dojo-cilium --verdict DROPPED
```
