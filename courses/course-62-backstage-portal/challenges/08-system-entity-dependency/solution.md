# System Entity and Service Dependencies — Solution

## system.yaml

```yaml
apiVersion: backstage.io/v1alpha1
kind: System
metadata:
  name: checkout-platform
  namespace: default
  description: "The complete checkout experience — cart, checkout orchestration, and payment processing"
  tags:
    - ecommerce
    - checkout
spec:
  owner: group:default/checkout-team
  domain: domain:default/ecommerce
```

## Updated component files

Add `spec.system: system:default/checkout-platform` to each component's spec block.

**cart-service.yaml** (add to spec):
```yaml
spec:
  type: service
  lifecycle: production
  owner: group:default/checkout-team
  system: system:default/checkout-platform
```

**checkout-service.yaml** (add to spec):
```yaml
spec:
  type: service
  lifecycle: production
  owner: group:default/checkout-team
  system: system:default/checkout-platform
  dependsOn:
    - component:default/cart-service
    - component:default/payment-gateway
```

**payment-gateway.yaml** (add to spec):
```yaml
spec:
  type: service
  lifecycle: production
  owner: group:default/checkout-team
  system: system:default/checkout-platform
```

## Explanation

### System entity structure

The `System` kind has a minimal spec:
- `spec.owner` — who owns the system (usually a team)
- `spec.domain` — which domain this system belongs to (optional but recommended)

No `spec.type` or `spec.lifecycle` — those are Component-specific.

### spec.system in Components

`spec.system` takes a fully-qualified entity reference: `system:default/checkout-platform`. When the catalog ingests this, it creates a bidirectional relation:

```
cart-service       --partOf-->        checkout-platform
checkout-platform  --hasPart-->       cart-service
```

The `hasPart` relation is computed by the stitcher — you don't set it manually.

### Domain hierarchy

```
Domain: ecommerce
  └── System: checkout-platform
        ├── Component: cart-service
        ├── Component: checkout-service
        └── Component: payment-gateway
```

This hierarchy is navigable in the Backstage UI: clicking through from the domain shows all systems, clicking a system shows all its components.

## Verification

```bash
bash verify.sh
```

**Flag: `KUBE{system_entity_groups_services}`**
