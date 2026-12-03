# OTel Operator on Kubernetes: Instrumentation CR, OpenTelemetryCollector CR, Target Allocator, and Prometheus CRD Bridge

> **Module 08 · Course 52** — The OpenTelemetry Operator extends Kubernetes with custom resources that declaratively manage Collectors and auto-instrumentation. This module covers every resource type, the target allocator for distributed tail sampling, and the Prometheus CRD bridge for Prometheus-native metrics pipelines.

---

## Installing the OTel Operator

The Operator is deployed as a standard Kubernetes Deployment with a webhook server. It requires `cert-manager` for TLS certificate management (or manual cert rotation).

```bash
# Install cert-manager (prerequisite)
kubectl apply -f https://github.com/cert-manager/cert-manager/releases/download/v1.14.5/cert-manager.yaml

# Install OTel Operator
kubectl apply -f https://github.com/open-telemetry/opentelemetry-operator/releases/download/v0.102.0/opentelemetry-operator.yaml
```

Verify:
```bash
kubectl get pods -n opentelemetry-operator-system
# opentelemetry-operator-controller-manager-xxx   2/2   Running
```

The Operator registers two CRDs: `opentelemetrycollectors.opentelemetry.io` and `instrumentations.opentelemetry.io`.

---

## OpenTelemetryCollector CR

The `OpenTelemetryCollector` CR replaces manually-written Deployments/DaemonSets/StatefulSets for the Collector. The Operator manages the lifecycle.

### Deployment Mode

```yaml
apiVersion: opentelemetry.io/v1beta1
kind: OpenTelemetryCollector
metadata:
  name: otel-gateway
  namespace: dojo-otel
spec:
  mode: deployment   # deployment | daemonset | statefulset | sidecar
  replicas: 2
  image: otel/opentelemetry-collector-contrib:0.102.0
  serviceAccount: otel-collector
  config:
    receivers:
      otlp:
        protocols:
          grpc:
            endpoint: 0.0.0.0:4317
          http:
            endpoint: 0.0.0.0:4318
    processors:
      memory_limiter:
        check_interval: 1s
        limit_mib: 400
      batch:
        timeout: 1s
    exporters:
      debug:
        verbosity: detailed
    service:
      pipelines:
        traces:
          receivers: [otlp]
          processors: [memory_limiter, batch]
          exporters: [debug]
```

The Operator creates:
- A `Deployment` (or DaemonSet/StatefulSet depending on mode)
- A `Service` (named `<cr-name>-collector`)
- A `ConfigMap` for the Collector config
- An `HPA` if `autoscaler` is set

### DaemonSet Mode (Agent)

```yaml
spec:
  mode: daemonset
  config:
    receivers:
      otlp:
        protocols:
          grpc:
            endpoint: 0.0.0.0:4317
    processors:
      k8sattributes:
        auth_type: serviceAccount
        extract:
          metadata: [k8s.pod.name, k8s.namespace.name, k8s.node.name]
      batch: {}
    exporters:
      otlp:
        endpoint: otel-gateway-collector:4317
        tls:
          insecure: true
    service:
      pipelines:
        traces:
          receivers: [otlp]
          processors: [k8sattributes, batch]
          exporters: [otlp]
```

### Sidecar Mode

Injects a Collector sidecar into the same pod as the application. Useful for per-pod isolation.

```yaml
spec:
  mode: sidecar
  # ... config ...
```

Trigger injection via pod annotation:
```yaml
annotations:
  sidecar.opentelemetry.io/inject: "true"
  # Or specify by name: "dojo-otel/otel-sidecar"
```

---

## Instrumentation CR

Covered in depth in Module 06. Key additions:

### Namespace-Scoped Targeting

An Instrumentation CR in namespace `dojo-otel` can be referenced by pods in any namespace:

```yaml
annotations:
  instrumentation.opentelemetry.io/inject-java: "dojo-otel/java-instrumentation"
```

### SDK-Level Configuration via CR

```yaml
spec:
  sampler:
    type: parentbased_traceidratio
    argument: "0.05"   # 5% sampling
  propagators:
    - tracecontext
    - baggage
  resource:
    addK8sUIDAttributes: true
  env:
    - name: OTEL_RESOURCE_ATTRIBUTES
      value: "deployment.environment=production"
```

The `sampler.argument` for `parentbased_traceidratio` is a float string. For `jaeger_remote` it is a URL: `endpoint=http://jaeger:14268/api/sampling`.

---

## Target Allocator

The Target Allocator (TA) solves two problems:

1. **Prometheus scrape target distribution**: distributes Prometheus scrape targets evenly across Collector replicas so no single replica is overloaded
2. **Tail sampling span routing**: distributes spans by TraceId to the same Collector replica, enabling tail sampling in a multi-replica gateway

### Enabling the Target Allocator

```yaml
apiVersion: opentelemetry.io/v1beta1
kind: OpenTelemetryCollector
metadata:
  name: otel-gateway
  namespace: dojo-otel
spec:
  mode: statefulset   # Required for TA
  replicas: 3
  targetAllocator:
    enabled: true
    serviceAccount: otel-target-allocator
    prometheusCR:
      enabled: true          # Watch PodMonitor and ServiceMonitor CRs
      scrapeInterval: 30s
    allocationStrategy: consistent-hashing  # or least-weighted
  config:
    receivers:
      prometheus:
        config:
          scrape_configs: []  # TA populates this dynamically
    # ... rest of config
```

The TA runs as a separate Deployment alongside the Collector. It watches the Kubernetes API for `PodMonitor` and `ServiceMonitor` CRs (from the Prometheus Operator CRDs), assigns each scrape target to a Collector replica, and injects the scrape config into each replica via its HTTP API.

### RBAC for Target Allocator

```yaml
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: otel-target-allocator
rules:
  - apiGroups: [""]
    resources: [pods, nodes, services, endpoints, namespaces]
    verbs: [get, list, watch]
  - apiGroups: [monitoring.coreos.com]
    resources: [podmonitors, servicemonitors, scrapeconfigs]
    verbs: [get, list, watch]
  - apiGroups: [opentelemetry.io]
    resources: [opentelemetrycollectors]
    verbs: [get, list, watch]
```

---

## Prometheus CRD Bridge

The Prometheus CRD bridge lets you define what to scrape using `ServiceMonitor` and `PodMonitor` CRs (originally from the Prometheus Operator) but have the OTel Collector do the actual scraping and convert results to OTLP metrics.

This is powerful if your backends speak OTLP but your services expose Prometheus `/metrics` endpoints.

### How It Works

1. Prometheus Operator CRDs installed (or just the CRDs, without the operator)
2. OTel Collector with TA enabled and `prometheusCR.enabled: true`
3. TA watches `ServiceMonitor`/`PodMonitor` CRs
4. TA distributes scrape targets to Collector replicas
5. Each Collector replica scrapes its assigned targets
6. Scraped metrics are converted from Prometheus format to OTLP
7. OTLP metrics are exported to Mimir, Thanos, or Tempo

```yaml
apiVersion: monitoring.coreos.com/v1
kind: ServiceMonitor
metadata:
  name: order-service
  namespace: dojo-otel
spec:
  selector:
    matchLabels:
      app: order-service
  endpoints:
    - port: metrics
      interval: 30s
      path: /metrics
```

The Collector's `prometheusreceiver` automatically picks up this `ServiceMonitor` via the TA.

---

## Autoscaling Collectors

The Operator supports HPA-based autoscaling:

```yaml
spec:
  autoscaler:
    minReplicas: 2
    maxReplicas: 10
    targetCPUUtilization: 70
    targetMemoryUtilization: 80
    # Custom metric (requires KEDA or custom metrics adapter):
    metrics:
      - type: Pods
        pods:
          metric:
            name: otelcol_processor_queued_retry_num_items_in_queue
          target:
            type: AverageValue
            averageValue: "1000"
```

For tail sampling, use StatefulSet mode with consistent hashing in the TA. This ensures that as replicas scale up/down, the TA rebalances targets and span routing without breaking in-flight traces (at the cost of brief sampling inconsistency during rescaling).

---

## Upgrading the Operator

The Operator uses a Helm chart or single-file YAML. Upgrade path:

```bash
kubectl apply -f https://github.com/open-telemetry/opentelemetry-operator/releases/download/v0.103.0/opentelemetry-operator.yaml
```

The Operator follows the OTel Collector release cycle. The `Instrumentation` CR images (autoinstrumentation-java, etc.) must be updated separately — they are pinned in the CR spec, not managed by the Operator image.

---

## Operator CR Status and Debugging

```bash
# Check collector status
kubectl describe opentelemetrycollector otel-gateway -n dojo-otel
# Status.Conditions: Ready=True

# Check instrumentation status
kubectl describe instrumentation java-instrumentation -n dojo-otel

# Check target allocator
kubectl logs -n dojo-otel deployment/otel-gateway-targetallocator

# Verify injected pods
kubectl get pod <pod-name> -n dojo-otel -o jsonpath='{.spec.initContainers[*].name}'
kubectl get pod <pod-name> -n dojo-otel -o jsonpath='{.spec.containers[0].env[*].name}'
```

---

## Common Operator Issues

| Symptom | Cause | Fix |
|---------|-------|-----|
| Pods not instrumented | Webhook not running | Check `opentelemetry-operator-controller-manager` pod logs |
| `JAVA_TOOL_OPTIONS` not set | Annotation typo or wrong namespace | Check annotation: `instrumentation.opentelemetry.io/inject-java` |
| Init container CrashLoopBackOff | Agent image pull failure or volume mount issue | Check init container logs: `kubectl logs <pod> -c opentelemetry-auto-instrumentation-java` |
| TA not assigning targets | Missing RBAC on ServiceMonitor CRD | Add `monitoring.coreos.com` to ClusterRole |
| Collector config rejected | YAML validation error in CR | Check `kubectl describe opentelemetrycollector` for validation errors |

---

## Debugging OTel Operator on Kubernetes

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Pods not instrumented after annotation is added | Operator webhook not running; cert-manager not ready | Check `kubectl get pods -n opentelemetry-operator-system`; verify webhook certificates: `kubectl describe mutatingwebhookconfigurations` |
| `OpenTelemetryCollector` CR stuck in reconciliation | Config YAML invalid in the CR; image pull failure | `kubectl describe opentelemetrycollector <name> -n dojo-otel` → check `status.conditions`; look at Operator logs for validation errors |
| Target Allocator not assigning scrape targets | Missing RBAC for `monitoring.coreos.com` CRDs; `prometheusCR.enabled` not set | Add `monitoring.coreos.com` to the TA ClusterRole; verify `targetAllocator.prometheusCR.enabled: true` in the CR |
| Operator webhook failing (TLS error) | cert-manager certificate not yet ready; certificate secret missing | Wait for `kubectl get certificate -n opentelemetry-operator-system` to show `Ready=True`; check cert-manager logs |
| Sidecar not injected into pod | Pod already running when annotation was added; webhook only fires on pod creation | Delete and recreate the pod (or trigger a rollout) after adding the annotation |
| Autoscaler oscillating (scaling up and down rapidly) | Custom metric target too sensitive; `stabilizationWindowSeconds` too small | Increase `stabilizationWindowSeconds` in the HPA spec; consider CPU/memory targets instead of queue depth for rapid-change signals |
| `ServiceMonitor` not picked up by Target Allocator | Prometheus Operator CRDs not installed; TA RBAC missing `scrapeconfigs` | Install Prometheus Operator CRDs (or just the CRDs); add `scrapeconfigs` to the TA ClusterRole verbs |

### Diagnose each

```bash
# Operator controller logs — primary debug source
kubectl logs -n opentelemetry-operator-system \
  deploy/opentelemetry-operator-controller-manager \
  -c manager --tail=100

# Check CR status and conditions
kubectl describe opentelemetrycollector otel-gateway -n dojo-otel
kubectl describe instrumentation java-instrumentation -n dojo-otel

# Target allocator health
kubectl logs -n dojo-otel \
  deploy/otel-gateway-targetallocator --tail=50

# Verify injection on a specific pod
kubectl get pod <pod-name> -n dojo-otel \
  -o jsonpath='{.spec.initContainers[*].name}'
kubectl get pod <pod-name> -n dojo-otel \
  -o jsonpath='{range .spec.containers[0].env[*]}{.name}={.value}{"\n"}{end}'
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the prerequisite for the OTel Operator and describe what breaks if it is absent.
2. Name the four deployment modes for the `OpenTelemetryCollector` CR and give one specific use case for each.
3. Explain what the Target Allocator solves for tail sampling in a multi-replica Collector deployment.
4. State what `targetAllocator.prometheusCR.enabled: true` enables and name the two Kubernetes CRD types it watches.
5. Explain the difference between annotating a pod with `"true"` vs. `"dojo-otel/java-instrumentation"` for the injection annotation.
6. Name the three Kubernetes resources the Operator creates when you apply an `OpenTelemetryCollector` CR in `deployment` mode.
7. State the two commands to verify that a pod was successfully instrumented by the Operator.
8. Explain what the Prometheus CRD bridge achieves and state one scenario where you'd use it over deploying the full Prometheus Operator.

➡ Challenges — begin with challenge 01 (Trace Propagation Gap) and work through all eight.
