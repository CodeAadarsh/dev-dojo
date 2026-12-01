# System Entity and Service Dependencies

A `System` entity groups related Components and APIs into a logical platform unit. When services declare `spec.system`, the catalog shows the dependency graph — which services belong to which system, and how systems relate to each other.

The setup script creates three service Component entities for the checkout platform (`cart-service`, `checkout-service`, `payment-gateway`) but no System entity, and no `spec.system` references in the components.

## Mission

1. Run `bash setup.sh`
2. Find the work directory: `~/.kube-dojo-work/backstage-portal/08-system-entity-dependency/`
3. Create `system.yaml` for a System entity with:
   - `kind: System`
   - `metadata.name: checkout-platform`
   - `metadata.namespace: default`
   - `spec.owner: group:default/checkout-team`
   - `spec.domain: domain:default/ecommerce`
4. Edit all three component files to add `spec.system: system:default/checkout-platform`
5. Run `bash verify.sh`

## Component Files

```
~/.kube-dojo-work/backstage-portal/08-system-entity-dependency/
├── system.yaml                  ← you create this
├── cart-service.yaml            ← add spec.system
├── checkout-service.yaml        ← add spec.system
└── payment-gateway.yaml         ← add spec.system
```

## Why This Matters

Without System entities, the catalog is a flat list of services. With them, you get a hierarchical view: `Domain > System > Component`. This maps directly to org structure — an `ecommerce` domain contains `checkout-platform` and `catalog-platform` systems, each containing their respective microservices. The dependency graph becomes navigable at the right altitude.
