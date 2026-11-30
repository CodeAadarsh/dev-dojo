# Writing a Reconciler

The cert-manager controller reconciles `Certificate` objects against a chain of `CertificateRequest`, `Order`, and `Challenge` resources — a full ACME flow expressed as owned child objects, each with its own lifecycle and status conditions. Every one of those flows starts with the same kubebuilder scaffold and the same reconcile function shape. This module takes you from `kubebuilder init` to a fully working Website operator that creates, updates, and self-heals Deployments and Services.

---

## 1. Kubebuilder Scaffolding

```bash
# Create a new operator project
mkdir website-operator && cd website-operator
kubebuilder init --domain dojo.io --repo github.com/dojo/website-operator

# Scaffold the API type and controller
kubebuilder create api --group dojo --version v1 --kind Website
# Answer y to both: Create Resource [y/n]? y; Create Controller [y/n]? y
```

Generated structure:

```
website-operator/
├── cmd/
│   └── main.go               # Manager setup, scheme registration, Start
├── api/
│   └── v1/
│       ├── website_types.go  # CRD struct — you edit this
│       ├── groupversion_info.go
│       └── zz_generated.deepcopy.go  # generated — NEVER edit by hand
├── internal/
│   └── controller/
│       └── website_controller.go  # Reconcile() stub — you implement this
├── config/
│   ├── crd/bases/            # generated CRD YAML (output of make manifests)
│   ├── rbac/                 # ClusterRole/Binding generated from markers
│   └── manager/              # Deployment YAML for the operator
├── go.mod
└── Makefile
```

Makefile targets you use constantly:

```bash
make generate    # regenerates zz_generated.deepcopy.go from your type definitions
make manifests   # regenerates CRD YAML and RBAC from +kubebuilder markers
make run         # runs the controller out-of-cluster using ~/.kube/config
make install     # applies CRDs to the cluster
make deploy      # builds image and deploys to cluster
```

**Run `make generate && make manifests` after every struct change.** The most common "my change has no effect" bug: the struct was edited but `make manifests` wasn't run. The CRD YAML in `config/crd/bases/` is stale. The cluster validates against the old schema. Your reconciler reads a type that doesn't match the applied CRD.

---

## 2. The Reconcile Function Anatomy

The full production shape of a Website reconciler:

```go
// internal/controller/website_controller.go
package controller

import (
    "context"
    "fmt"

    appsv1 "k8s.io/api/apps/v1"
    corev1 "k8s.io/api/core/v1"
    apierrors "k8s.io/apimachinery/pkg/api/errors"
    metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
    "k8s.io/apimachinery/pkg/runtime"
    "k8s.io/apimachinery/pkg/types"
    ctrl "sigs.k8s.io/controller-runtime"
    "sigs.k8s.io/controller-runtime/pkg/client"
    "sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
    "sigs.k8s.io/controller-runtime/pkg/log"

    websitev1 "github.com/dojo/website-operator/api/v1"
)

const websiteFinalizer = "dojo.io/website-cleanup"

// +kubebuilder:rbac:groups=dojo.io,resources=websites,verbs=get;list;watch;create;update;patch;delete
// +kubebuilder:rbac:groups=dojo.io,resources=websites/status,verbs=get;update;patch
// +kubebuilder:rbac:groups=dojo.io,resources=websites/finalizers,verbs=update
// +kubebuilder:rbac:groups=apps,resources=deployments,verbs=get;list;watch;create;update;patch;delete
// +kubebuilder:rbac:groups=core,resources=services,verbs=get;list;watch;create;update;patch;delete

type WebsiteReconciler struct {
    client.Client
    Scheme *runtime.Scheme
}

func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    log := log.FromContext(ctx).WithValues("website", req.NamespacedName)

    // Step 1: Fetch the Website. IgnoreNotFound handles the race where the object
    // is deleted between enqueue time and reconcile time.
    var website websitev1.Website
    if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }

    // Step 2: Deletion path — check BEFORE adding finalizer to avoid adding to a deleting object.
    if !website.DeletionTimestamp.IsZero() {
        return r.handleDeletion(ctx, &website)
    }

    // Step 3: Ensure finalizer present (only for live objects).
    if !controllerutil.ContainsFinalizer(&website, websiteFinalizer) {
        controllerutil.AddFinalizer(&website, websiteFinalizer)
        // Update triggers a Watch event → next reconcile has the finalizer.
        return ctrl.Result{}, r.Update(ctx, &website)
    }

    // Step 4: Reconcile child resources.
    if err := r.reconcileDeployment(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("reconcile deployment: %w", err)
    }
    if err := r.reconcileService(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("reconcile service: %w", err)
    }

    // Step 5: Update status to reflect observed state.
    if err := r.updateStatus(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("update status: %w", err)
    }

    log.Info("reconciled successfully")
    return ctrl.Result{}, nil
}
```

---

## 3. Creating and Updating Owned Resources

`controllerutil.CreateOrUpdate` is the idiomatic write primitive. It performs a get internally; if the object doesn't exist, it creates; if it does, it calls your mutate func and patches.

```go
func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *websitev1.Website) error {
    deploy := &appsv1.Deployment{
        ObjectMeta: metav1.ObjectMeta{
            Name:      website.Name,
            Namespace: website.Namespace,
        },
    }
    _, err := controllerutil.CreateOrUpdate(ctx, r.Client, deploy, func() error {
        // Set owner reference — cascading GC when Website is deleted.
        if err := controllerutil.SetControllerReference(website, deploy, r.Scheme); err != nil {
            return err
        }

        // Mutate func: set desired state unconditionally.
        // Called for BOTH create and update — always overwrite, never skip.
        replicas := website.Spec.Replicas
        deploy.Spec = appsv1.DeploymentSpec{
            Replicas: &replicas,
            Selector: &metav1.LabelSelector{
                MatchLabels: map[string]string{"app": website.Name},
            },
            Template: corev1.PodTemplateSpec{
                ObjectMeta: metav1.ObjectMeta{
                    Labels: map[string]string{"app": website.Name},
                },
                Spec: corev1.PodSpec{
                    Containers: []corev1.Container{
                        {
                            Name:  "web",
                            Image: "nginx:1.27-alpine",
                            Ports: []corev1.ContainerPort{{ContainerPort: 80}},
                            Env: []corev1.EnvVar{
                                {Name: "WEBSITE_URL", Value: website.Spec.URL},
                            },
                        },
                    },
                },
            },
        }
        return nil
    })
    return err
}

func (r *WebsiteReconciler) reconcileService(ctx context.Context, website *websitev1.Website) error {
    svc := &corev1.Service{
        ObjectMeta: metav1.ObjectMeta{
            Name:      website.Name,
            Namespace: website.Namespace,
        },
    }
    _, err := controllerutil.CreateOrUpdate(ctx, r.Client, svc, func() error {
        if err := controllerutil.SetControllerReference(website, svc, r.Scheme); err != nil {
            return err
        }
        svc.Spec = corev1.ServiceSpec{
            Selector: map[string]string{"app": website.Name},
            Ports: []corev1.ServicePort{
                {Port: 80, Protocol: corev1.ProtocolTCP},
            },
        }
        return nil
    })
    return err
}
```

---

## 4. SetControllerReference vs SetOwnerReference

Both functions add an entry to `metadata.ownerReferences`, but with different semantics:

| Function | controller flag | Multiple allowed? | GC behavior |
|----------|----------------|-------------------|-------------|
| `SetControllerReference` | `controller: true` | No (only one controller per object) | Cascading delete when owner is deleted |
| `SetOwnerReference` | `controller: false` | Yes | Same cascading delete, but no "controller" designation |

Use `SetControllerReference` for child resources your operator directly manages. The `controller: true` flag tells `Owns()` watches which parent to enqueue when this child changes.

**Cross-namespace ownership is not supported.** If the parent (Website) is namespace-scoped and the child is in a different namespace, you cannot use `SetControllerReference`. Use a finalizer to manage cross-namespace children explicitly.

---

## 5. Requeue Strategies

```go
// Scenario 1: Everything is healthy, wait for the next Watch event.
return ctrl.Result{}, nil

// Scenario 2: External system has no watch; poll every 30s.
// Example: checking a cloud DNS record propagation status.
return ctrl.Result{RequeueAfter: 30 * time.Second}, nil

// Scenario 3: Transient error — the work queue applies exponential back-off.
return ctrl.Result{}, fmt.Errorf("external API unavailable: %w", err)

// Scenario 4: Need to re-evaluate soon (e.g., a resource was just created and
// status may not be ready yet). Use a short RequeueAfter, NOT Requeue: true.
return ctrl.Result{RequeueAfter: 5 * time.Second}, nil

// WRONG — creates a hot loop:
return ctrl.Result{Requeue: true}, nil // immediate requeue, every time, forever
```

The error-return path is the standard retry mechanism. Never swallow errors to avoid retries — if something is wrong, return the error so the work queue backs off correctly.

---

## 6. SetupWithManager and RBAC Markers

```go
func (r *WebsiteReconciler) SetupWithManager(mgr ctrl.Manager) error {
    return ctrl.NewControllerManagedBy(mgr).
        For(&websitev1.Website{},
            builder.WithPredicates(predicate.GenerationChangedPredicate{})).
        Owns(&appsv1.Deployment{}).
        Owns(&corev1.Service{}).
        Complete(r)
}
```

The RBAC markers above the Reconcile function generate a ClusterRole via `make manifests`:

```yaml
# config/rbac/role.yaml (generated output)
apiVersion: rbac.authorization.k8s.io/v1
kind: ClusterRole
metadata:
  name: website-operator-manager-role
rules:
- apiGroups: ["dojo.io"]
  resources: ["websites"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: ["dojo.io"]
  resources: ["websites/status"]
  verbs: ["get", "update", "patch"]
- apiGroups: ["apps"]
  resources: ["deployments"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
- apiGroups: [""]
  resources: ["services"]
  verbs: ["get", "list", "watch", "create", "update", "patch", "delete"]
```

---

## 7. The Reconcile Decision Tree

```
Reconcile(ctx, req) called
         │
         ▼
   r.Get(website)
         │
    Not Found? ──yes──► return nil (object deleted, nothing to do)
         │
         ▼
  DeletionTimestamp != zero? ──yes──► handleDeletion()
         │                                   │
         ▼                                   └──► cleanup + remove finalizer + return
  Has finalizer? ──no──► add finalizer + r.Update() + return
         │
         ▼
  reconcileDeployment()
  reconcileService()
  updateStatus()
         │
         ▼
  return nil (success)
         │
         └── on error at any step: return err (exponential backoff retry)
```

---

## 8. Server-Side Apply

For complex objects with many fields managed by multiple parties, server-side apply (SSA) is cleaner than patch:

```go
// Server-side apply: declare the full desired state; server merges it
// using field ownership tracking. Idempotent and conflict-resilient.
deploy := buildDeployment(website) // build the full desired Deployment
deploy.ManagedFields = nil          // let the server manage this

if err := r.Patch(ctx, deploy, client.Apply, client.FieldOwner("website-operator")); err != nil {
    return fmt.Errorf("server-side apply deployment: %w", err)
}
```

SSA tracks which fields each manager owns. If two controllers both try to manage the same field, the API server returns a conflict error. This prevents uncoordinated overwriting.

For most simple operators, `controllerutil.CreateOrUpdate` with strategic merge patch is sufficient. Use SSA when: multiple controllers legitimately share an object (e.g., the HPA and your operator both set Deployment replicas), or when you want to avoid specifying every field explicitly.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| `kubectl get websites` → "no matches for kind" after `make manifests` | CRD YAML generated but not applied | `kubectl apply -f config/crd/bases/` or `make install` |
| Deployment never created after Website CR is applied | `Owns(&appsv1.Deployment{})` missing, or appsv1 not in scheme, or RBAC missing `deployments` verbs | Check `SetupWithManager` for `Owns()`; check scheme registration; check RBAC with `kubectl auth can-i create deployments --as=system:serviceaccount:dojo-operators:website-operator-sa` |
| Deployment spec reset to wrong values on update | Mutate func in `CreateOrUpdate` conditionally sets fields (skips some on update) | Always set all desired fields in the mutate func unconditionally |
| `resource version conflict` logged every reconcile | Using `r.Update()` while another controller or the user is also updating the object | Switch to `r.Patch()` with `client.MergeFrom(obj.DeepCopy())` — merge patches are conflict-resilient |
| `r.Status().Update()` returns no error but status stays empty | Missing `+kubebuilder:subresource:status` marker on the type, or CRD YAML not regenerated/reapplied | Add marker, `make manifests`, `kubectl apply -f config/crd/bases/` |
| Controller has permission errors after RBAC marker changes | `make manifests` regenerated the ClusterRole but it wasn't re-applied | `kubectl apply -f config/rbac/` or `make deploy` |

---

## Checkpoint

**1. What is the difference between `make generate` and `make manifests`? Name a bug caused by running only one.**

`make generate` regenerates the `zz_generated.deepcopy.go` file from your type structs (implements `runtime.Object` interface). `make manifests` regenerates CRD YAML and RBAC YAML from `+kubebuilder` markers in comments. If you add a validation marker to a field and run only `make generate`, the Go code compiles but the CRD schema in the cluster still lacks the validation — the API server accepts invalid values silently.

**2. Why is the mutate func in `controllerutil.CreateOrUpdate` called for both create and update? What bug results from conditionally setting fields only on create?**

`CreateOrUpdate` does a get internally. If the object doesn't exist, it creates using the state you set in the mutate func. If it exists, it calls the mutate func again to get your desired state, then patches. If your mutate func conditionally sets fields (e.g., `if deploy.Spec.Replicas == nil { deploy.Spec.Replicas = &desired }`), it won't correct drift when the Deployment already exists but has wrong values.

**3. What is `SetControllerReference` and what breaks if you forget it?**

`SetControllerReference` adds an `ownerReferences` entry with `controller: true` on the child object. It enables two things: cascading GC (deleting the Website deletes the Deployment/Service automatically) and `Owns()` watches (changes to the owned Deployment trigger a Website reconcile). Without it, children accumulate permanently after Websites are deleted, and Deployment deletions are never self-healed.

**4. When should you return `ctrl.Result{RequeueAfter: ...}` vs returning an error?**

Return `RequeueAfter` when you need to poll something that won't generate a Watch event — like waiting for a DNS record to propagate or an external API to become healthy. Return an error when something went wrong and you want exponential back-off (the work queue applies 5ms→1000s back-off on errors). Never return `Requeue: true` in a success path — it creates a hot loop with no back-off.

**5. What RBAC is required for a Website operator to manage Deployments, Services, and its own CRD?**

`websites` and `websites/status`: get, list, watch, create, update, patch, delete. `websites/finalizers`: update. `deployments`: get, list, watch, create, update, patch, delete. `services`: get, list, watch, create, update, patch, delete. All under a ClusterRole bound to the operator's ServiceAccount via ClusterRoleBinding.

**6. What is server-side apply and when does it make sense over `controllerutil.CreateOrUpdate`?**

Server-side apply (SSA) sends the desired full object state with a field manager identifier. The API server merges it using field ownership tracking — each field is owned by one manager, and conflicts are reported explicitly. Use SSA when multiple controllers legitimately need to manage different fields of the same object (e.g., HPA sets replicas while your operator sets other fields). For simple operators that fully own their child objects, `CreateOrUpdate` is sufficient and simpler.

➡ Next up: **Finalizers and Deletion** — the deletion lifecycle, the deadlock trap, and the "remove finalizer last" rule.
