# Solution: First Reconciler

## Complete reconciler.go Implementation

```go
package websitereconciler

import (
    "context"
    "fmt"

    appsv1 "k8s.io/api/apps/v1"
    corev1 "k8s.io/api/core/v1"
    apierrors "k8s.io/apimachinery/pkg/api/errors"
    metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
    "k8s.io/apimachinery/pkg/runtime"
    ctrl "sigs.k8s.io/controller-runtime"
    "sigs.k8s.io/controller-runtime/pkg/client"
    "sigs.k8s.io/controller-runtime/pkg/controller/controllerutil"
)

type WebsiteReconciler struct {
    client.Client
    Scheme *runtime.Scheme
}

func (r *WebsiteReconciler) Reconcile(ctx context.Context, req ctrl.Request) (ctrl.Result, error) {
    var website Website
    if err := r.Get(ctx, req.NamespacedName, &website); err != nil {
        // IsNotFound is normal: object was deleted between enqueue and reconcile.
        return ctrl.Result{}, client.IgnoreNotFound(err)
    }

    if err := r.reconcileDeployment(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("reconcile deployment: %w", err)
    }
    if err := r.reconcileService(ctx, &website); err != nil {
        return ctrl.Result{}, fmt.Errorf("reconcile service: %w", err)
    }

    return ctrl.Result{}, nil
}

func (r *WebsiteReconciler) reconcileDeployment(ctx context.Context, website *Website) error {
    replicas := website.Spec.Replicas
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
                        },
                    },
                },
            },
        }
        return nil
    })
    return err
}

func (r *WebsiteReconciler) reconcileService(ctx context.Context, website *Website) error {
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

Note: `apierrors` import is included but not used here — `client.IgnoreNotFound` wraps the check. Add it back if you need explicit `apierrors.IsNotFound` checks in helper functions.

## Why controllerutil.CreateOrUpdate

`controllerutil.CreateOrUpdate` is the idiomatic approach because:

1. It does a `Get` internally — no race condition between your check and the write
2. It handles both create (object absent) and update (object present) with one call
3. The mutate func is called in both cases — set all desired fields unconditionally
4. Calling it multiple times with the same desired state is a no-op (idempotent)

## Why SetControllerReference

`SetControllerReference` adds an `ownerReference` with `controller: true` to the child object. This enables:

1. **Cascading GC**: deleting the Website → all owned Deployments/Services are garbage collected automatically
2. **Watch triggers**: `Owns(&appsv1.Deployment{})` in `SetupWithManager` uses the ownerReference to map a Deployment event back to its parent Website. This is how self-healing works.

The UID on the Website object (set by the API server) is what `SetControllerReference` uses to populate `ownerReference.uid`. In tests, you must set a non-empty UID on the Website for SetControllerReference to work: `UID: "test-uid-1234"`.
