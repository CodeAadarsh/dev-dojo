# Challenge 08 — XDP Drop Program Discovery

## Scenario

A security engineer deployed a pod that:
1. Loads a simple XDP eBPF program into the kernel
2. The XDP program drops all packets from a specific source IP (simulated DDoS mitigation)
3. After successfully loading the program, the pod annotates itself with benchmark results including the flag

The pod is running in `dojo-cilium`. Your job is to find it, understand what it's doing, and extract the flag from its annotations.

## What You'll Learn

- How XDP programs are attached and verified at runtime
- Pod annotations as a metadata channel for BPF program state
- Using `kubectl get pod -o jsonpath` to extract annotations
- Reading BPF program information with `bpftool`

## Setup

```bash
bash setup.sh
```

## Task

1. Find the XDP benchmark pod in `dojo-cilium`
2. Read its annotations to find the flag
3. Understand the XDP program it loaded (inspect the `bpf.xdp/program-source` annotation)

## Hints

The flag is in a pod annotation. Use:

```bash
kubectl get pods -n dojo-cilium
kubectl describe pod <xdp-pod-name> -n dojo-cilium
```

Or with jsonpath:

```bash
kubectl get pod <xdp-pod-name> -n dojo-cilium \
  -o jsonpath='{.metadata.annotations}'
```

Look for an annotation whose value starts with `KUBE{`.
