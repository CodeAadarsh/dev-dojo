# Module 07 — Kubernetes Operator in Rust

## Why kube-rs?

The official Kubernetes Go SDK (`controller-runtime`) is excellent but has a large runtime surface. `kube-rs` provides the same Controller pattern in Rust — typed CRD deserialization, automatic watch-based triggers, server-side apply, and status subresource updates — with the memory footprint of a Rust binary and the compile-time guarantees of its type system.

Production users include Linkerd (control plane components) and various open-source operators.

---

## 1. CRD Definition with `kube::CustomResource`

Define your CRD as a Rust struct and derive `CustomResource`:

```rust
use kube::CustomResource;
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

#[derive(CustomResource, Debug, Serialize, Deserialize, Clone, JsonSchema)]
#[kube(
    group = "example.io",
    version = "v1alpha1",
    kind = "Widget",
    namespaced,
    status = "WidgetStatus",
    shortname = "wg"
)]
pub struct WidgetSpec {
    pub replicas: u32,
    pub image: String,
}

#[derive(Debug, Serialize, Deserialize, Clone, JsonSchema)]
pub struct WidgetStatus {
    pub ready: bool,
    pub message: String,
}
```

Generate and apply the CRD YAML:

```bash
# In your code or via a separate binary
let crd = Widget::crd();
let yaml = serde_yaml::to_string(&crd)?;
println!("{yaml}");
```

```bash
cargo run --bin generate-crds | kubectl apply -f -
```

---

## 2. The Controller Pattern

The controller loop:

1. **Watch** the resource for Add/Update/Delete events
2. **Reconcile** — bring actual state in line with desired state declared in the spec
3. **Report** — update `status` with current observations
4. **Requeue** — schedule another reconcile if transient errors occur

```rust
use kube::{
    api::{Api, Patch, PatchParams},
    client::Client,
    runtime::controller::{Action, Controller},
    runtime::watcher::Config,
    ResourceExt,
};
use std::sync::Arc;
use std::time::Duration;
use tokio::time;

struct Context {
    client: Client,
}

async fn reconcile(widget: Arc<Widget>, ctx: Arc<Context>) -> Result<Action, Error> {
    let name = widget.name_any();
    let ns = widget.namespace().unwrap_or_default();
    let widgets: Api<Widget> = Api::namespaced(ctx.client.clone(), &ns);

    // 1. Read desired state from spec
    let desired_replicas = widget.spec.replicas;

    // 2. Ensure dependents exist (e.g., a Deployment)
    ensure_deployment(&ctx.client, &ns, &name, &widget.spec).await?;

    // 3. Update status
    let status = serde_json::json!({
        "status": {
            "ready": true,
            "message": format!("Deployment synced with {desired_replicas} replicas")
        }
    });
    widgets
        .patch_status(&name, &PatchParams::apply("widget-controller"), &Patch::Merge(&status))
        .await?;

    // 4. Normal requeue after 5 minutes
    Ok(Action::requeue(Duration::from_secs(300)))
}

fn error_policy(widget: Arc<Widget>, error: &Error, _ctx: Arc<Context>) -> Action {
    eprintln!("reconcile error on {}: {error}", widget.name_any());
    Action::requeue(Duration::from_secs(30))
}
```

---

## 3. Wiring the Controller

```rust
#[tokio::main]
async fn main() -> anyhow::Result<()> {
    let client = Client::try_default().await?;
    let widgets: Api<Widget> = Api::all(client.clone());
    let ctx = Arc::new(Context { client: client.clone() });

    Controller::new(widgets, Config::default())
        .run(reconcile, error_policy, ctx)
        .for_each(|res| async move {
            match res {
                Ok((obj, action)) => println!("reconciled {} → {action:?}", obj.name),
                Err(e)            => eprintln!("reconciler failed: {e}"),
            }
        })
        .await;

    Ok(())
}
```

`Controller::new` establishes a watch. When any `Widget` changes, Tokio delivers it to `reconcile` via an internal channel. The controller deduplicates — if the same object changes 100 times in quick succession, it reconciles once at the latest version.

---

## 4. Watching Related Resources

Trigger reconciliation when a related resource changes (e.g., a ConfigMap owned by your Widget):

```rust
use kube::runtime::reflector::ObjectRef;

Controller::new(widgets, Config::default())
    .owns(Api::<ConfigMap>::all(client.clone()), Config::default())
    // .watches(...) for non-owner relations
    .run(reconcile, error_policy, ctx)
```

The `owns` method watches ConfigMaps and re-enqueues the owning Widget when any of its ConfigMaps change. The owner reference must be set on the ConfigMap's `ownerReferences` field.

---

## 5. Finalizers

Finalizers prevent a resource from being deleted until your cleanup logic completes:

```rust
use kube::runtime::finalizer::{finalizer, Event};

const FINALIZER: &str = "widget.example.io/cleanup";

async fn reconcile(widget: Arc<Widget>, ctx: Arc<Context>) -> Result<Action, Error> {
    let widgets: Api<Widget> = Api::namespaced(ctx.client.clone(), &widget.namespace().unwrap());

    finalizer(&widgets, FINALIZER, widget, |event| async {
        match event {
            Event::Apply(w)   => apply(ctx.clone(), &w).await,
            Event::Cleanup(w) => cleanup(ctx.clone(), &w).await,
        }
    })
    .await
    .map_err(|e| e.into())
}

async fn cleanup(ctx: Arc<Context>, widget: &Widget) -> Result<Action, Error> {
    // Delete child resources, revoke access, etc.
    println!("cleaning up {}", widget.name_any());
    Ok(Action::await_change())
}
```

`finalizer` automatically adds the finalizer string to `metadata.finalizers` on first apply, and removes it after cleanup completes.

---

## 6. Status Subresource Updates

The status subresource is a separate REST endpoint (`/status`) that isolates spec writes from status writes. Update it with `patch_status` using server-side apply:

```rust
let patch = serde_json::json!({
    "apiVersion": "example.io/v1alpha1",
    "kind": "Widget",
    "metadata": { "name": name },
    "status": {
        "ready": true,
        "observedGeneration": widget.metadata.generation.unwrap_or(0)
    }
});

widgets.patch_status(name, &PatchParams::apply("widget-controller"), &Patch::Apply(patch)).await?;
```

Always record `observedGeneration` in status — it lets clients distinguish "the controller has not seen this spec version yet" from "the controller has reconciled and the system is in the desired state."

---

## 7. Leader Election

In production, run multiple controller replicas with leader election to ensure only one reconciles at a time while others stand by for failover:

```rust
use kube::runtime::leaderelection::{LeaderElector, LeaderElectorConfig};

let config = LeaderElectorConfig {
    lock_name: "widget-controller-lock".to_string(),
    namespace: "kube-system".to_string(),
    ..Default::default()
};

let elector = LeaderElector::new(client.clone(), config);
elector.run(async { run_controller(client).await }).await;
```

`kube-rs` v0.90+ has built-in leader election. For earlier versions, use the `kube-leader-election` crate.

---

## 8. Cargo.toml for a kube-rs Controller

```toml
[dependencies]
kube = { version = "0.90", features = ["runtime", "derive", "client"] }
k8s-openapi = { version = "0.22", features = ["v1_30"] }
schemars = "0.8"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
serde_yaml = "0.9"
tokio = { version = "1", features = ["full"] }
anyhow = "1"
thiserror = "1"
tracing = "0.1"
tracing-subscriber = { version = "0.3", features = ["env-filter"] }
```

---

## Summary

| Component | Role |
|---|---|
| `CustomResource` derive | Generate CRD YAML and typed Rust struct from spec |
| `Controller::new` | Watch resources and dispatch to `reconcile` fn |
| `reconcile` fn | Desired-state enforcement; returns `Action::requeue` |
| `error_policy` fn | Backoff strategy on reconcile errors |
| `owns` / `watches` | Trigger reconcile from dependent resource changes |
| `finalizer` | Run cleanup before resource is deleted |
| `patch_status` | Update status subresource independently of spec |
| Leader election | Only one controller instance reconciles at a time |

**Next:** Module 08 covers gRPC with tonic — protobuf code generation, server/client streaming, and interceptors.
