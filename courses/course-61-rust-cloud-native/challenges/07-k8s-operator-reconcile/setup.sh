#!/usr/bin/env bash
# Setup for challenge 07-k8s-operator-reconcile
# Deploys the Greeter CRD and creates a Rust scaffold.
set -euo pipefail

SLUG="07-k8s-operator-reconcile"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
NAMESPACE="dojo-operator"
mkdir -p "$WORK/src"

# ── Check prerequisites ───────────────────────────────────────────────────────
command -v kubectl >/dev/null 2>&1 || { echo "kubectl not found — install it and configure a cluster"; exit 1; }
kubectl cluster-info >/dev/null 2>&1 || { echo "No reachable Kubernetes cluster — start minikube/kind first"; exit 1; }

# ── Create namespace ──────────────────────────────────────────────────────────
kubectl create namespace "$NAMESPACE" --dry-run=client -o yaml | kubectl apply -f -

# ── Deploy CRD ───────────────────────────────────────────────────────────────
kubectl apply -f - << 'CRDEOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: greeters.dojo.example.io
spec:
  group: dojo.example.io
  names:
    kind: Greeter
    plural: greeters
    singular: greeter
    shortNames: ["gr"]
  scope: Namespaced
  versions:
    - name: v1alpha1
      served: true
      storage: true
      schema:
        openAPIV3Schema:
          type: object
          properties:
            spec:
              type: object
              required: ["name"]
              properties:
                name:
                  type: string
                  description: "The name to greet"
      subresources:
        status: {}
CRDEOF

echo "CRD deployed. Waiting for it to be established..."
kubectl wait --for=condition=Established crd/greeters.dojo.example.io --timeout=30s

# ── Apply a test Greeter instance ─────────────────────────────────────────────
kubectl apply -f - << 'GREOF'
apiVersion: dojo.example.io/v1alpha1
kind: Greeter
metadata:
  name: alice
  namespace: dojo-operator
spec:
  name: "Alice"
GREOF

echo "Test Greeter 'alice' applied in namespace $NAMESPACE"

# ── Rust project scaffold ─────────────────────────────────────────────────────
cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "k8s-operator-reconcile"
version = "0.1.0"
edition = "2021"

[dependencies]
kube = { version = "0.90", features = ["runtime", "derive", "client"] }
k8s-openapi = { version = "0.22", features = ["v1_30"] }
schemars = "0.8"
serde = { version = "1", features = ["derive"] }
serde_json = "1"
tokio = { version = "1", features = ["full"] }
anyhow = "1"
thiserror = "1"
tracing = "0.1"
tracing-subscriber = "0.3"
EOF

cat > "$WORK/src/main.rs" << 'EOF'
use std::collections::BTreeMap;
use std::sync::Arc;
use std::time::Duration;

use anyhow::Result;
use k8s_openapi::api::core::v1::ConfigMap;
use k8s_openapi::apimachinery::pkg::apis::meta::v1::ObjectMeta;
use kube::{
    api::{Api, Patch, PatchParams},
    client::Client,
    runtime::{
        controller::{Action, Controller},
        watcher::Config,
    },
    CustomResource, ResourceExt,
};
use schemars::JsonSchema;
use serde::{Deserialize, Serialize};

// ── CRD type definition ───────────────────────────────────────────────────────

#[derive(CustomResource, Debug, Clone, Serialize, Deserialize, JsonSchema)]
#[kube(
    group = "dojo.example.io",
    version = "v1alpha1",
    kind = "Greeter",
    namespaced,
    status = "GreeterStatus"
)]
pub struct GreeterSpec {
    pub name: String,
}

#[derive(Debug, Clone, Serialize, Deserialize, JsonSchema, Default)]
pub struct GreeterStatus {
    pub ready: bool,
}

// ── Controller context ────────────────────────────────────────────────────────

struct Ctx {
    client: Client,
}

// ── Reconciler ───────────────────────────────────────────────────────────────

async fn reconcile(greeter: Arc<Greeter>, ctx: Arc<Ctx>) -> Result<Action, anyhow::Error> {
    let name = greeter.name_any();
    let ns = greeter.namespace().unwrap_or_else(|| "default".to_string());

    // TODO: implement the reconcile function:
    // 1. Get the Api<ConfigMap> for the namespace
    // 2. Build a ConfigMap with:
    //    - name = greeter's name
    //    - namespace = greeter's namespace
    //    - data: {"greeting": "Hello, <spec.name>!"}
    // 3. Apply it with server-side apply (PatchParams::apply("greeter-controller"))
    //    using Patch::Apply
    // 4. Return Action::requeue(Duration::from_secs(300))

    todo!("implement reconcile: create/update ConfigMap from Greeter spec")
}

fn error_policy(_greeter: Arc<Greeter>, error: &anyhow::Error, _ctx: Arc<Ctx>) -> Action {
    eprintln!("reconcile error: {error}");
    Action::requeue(Duration::from_secs(30))
}

// ── Main ─────────────────────────────────────────────────────────────────────

#[tokio::main]
async fn main() -> Result<()> {
    tracing_subscriber::fmt::init();

    let client = Client::try_default().await?;
    let greeters: Api<Greeter> = Api::all(client.clone());
    let ctx = Arc::new(Ctx { client });

    println!("Starting Greeter controller...");

    Controller::new(greeters, Config::default())
        .run(reconcile, error_policy, ctx)
        .for_each(|res| async move {
            match res {
                Ok((obj, _action)) => println!("reconciled: {}", obj.name),
                Err(e) => eprintln!("reconciler error: {e}"),
            }
        })
        .await;

    Ok(())
}
EOF

echo ""
echo "Setup complete: $WORK"
echo ""
echo "Steps:"
echo "  1. Implement the TODO in src/main.rs"
echo "  2. cargo run (runs the controller locally against your cluster)"
echo "  3. bash verify.sh (in a second terminal)"