#!/usr/bin/env bash
# setup.sh for 01-define-a-crd
# Creates a Go project stub for the Website CRD challenge and ships a reference CRD YAML.
# Idempotent — safe to re-run.
set -euo pipefail

SLUG="01-define-a-crd"
WORK="$HOME/.kube-dojo-work/course-50/$SLUG"

# ── Context check ─────────────────────────────────────────────────────────────
ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'."
  echo "         Run: kubectl config use-context kind-dojo"
fi

# ── Create work directory ─────────────────────────────────────────────────────
mkdir -p "$WORK/config/crd/bases"
mkdir -p "$WORK/api/v1"

# ── Create dojo-operators namespace (idempotent) ──────────────────────────────
kubectl create namespace dojo-operators --dry-run=client -o yaml | kubectl apply -f - 2>/dev/null || true

# ── go.mod ───────────────────────────────────────────────────────────────────
cat > "$WORK/go.mod" << 'EOF'
module github.com/dojo/website-crd

go 1.22

require (
	k8s.io/apimachinery v0.29.3
	sigs.k8s.io/controller-runtime v0.17.3
)
EOF

# ── website_types.go stub — learner adds the correct markers ──────────────────
cat > "$WORK/api/v1/website_types.go" << 'GOEOF'
package v1

import (
	metav1 "k8s.io/apimachinery/pkg/apis/meta/v1"
)

// TODO: Add kubebuilder markers here for the Website type.
// Required markers:
//   +kubebuilder:object:root=true
//   +kubebuilder:subresource:status
//   +kubebuilder:resource:scope=Namespaced,categories=dojo,shortName=ws
//   +kubebuilder:printcolumn:name="URL",type="string",JSONPath=".spec.url"
//   +kubebuilder:printcolumn:name="Replicas",type="integer",JSONPath=".spec.replicas"

// Website manages a Deployment and Service for a web application.
type Website struct {
	metav1.TypeMeta   `json:",inline"`
	metav1.ObjectMeta `json:"metadata,omitempty"`

	Spec   WebsiteSpec   `json:"spec,omitempty"`
	Status WebsiteStatus `json:"status,omitempty"`
}

type WebsiteSpec struct {
	// TODO: Add validation markers:
	//   Replicas: minimum=1, maximum=10, default=1
	//   URL: required, pattern=^https?://, minLength=1
	//
	// Replicas is the number of pod replicas for the backing Deployment.
	Replicas int32 `json:"replicas,omitempty"`

	// URL is the web address this Website serves.
	URL string `json:"url"`
}

type WebsiteStatus struct {
	ReadyReplicas      int32              `json:"readyReplicas,omitempty"`
	ObservedGeneration int64              `json:"observedGeneration,omitempty"`
	Conditions         []metav1.Condition `json:"conditions,omitempty"`
}

// +kubebuilder:object:root=true

// WebsiteList contains a list of Website objects.
type WebsiteList struct {
	metav1.TypeMeta `json:",inline"`
	metav1.ListMeta `json:"metadata,omitempty"`
	Items           []Website `json:"items"`
}
GOEOF

# ── Reference CRD YAML — apply this if you don't have controller-gen ──────────
cat > "$WORK/config/crd/bases/dojo.io_websites.yaml" << 'EOF'
apiVersion: apiextensions.k8s.io/v1
kind: CustomResourceDefinition
metadata:
  name: websites.dojo.io
spec:
  group: dojo.io
  names:
    kind: Website
    listKind: WebsiteList
    plural: websites
    singular: website
    shortNames:
      - ws
    categories:
      - dojo
  scope: Namespaced
  versions:
    - name: v1
      served: true
      storage: true
      schema:
        openAPIV3Schema:
          description: Website manages a Deployment and Service for a web application.
          type: object
          properties:
            apiVersion:
              type: string
            kind:
              type: string
            metadata:
              type: object
            spec:
              type: object
              required:
                - url
              properties:
                replicas:
                  description: Replicas is the number of pod replicas for the backing Deployment.
                  type: integer
                  format: int32
                  minimum: 1
                  maximum: 10
                  default: 1
                url:
                  description: URL is the web address this Website serves. Must start with http:// or https://.
                  type: string
                  pattern: '^https?://'
                  minLength: 1
            status:
              type: object
              properties:
                readyReplicas:
                  type: integer
                  format: int32
                observedGeneration:
                  type: integer
                  format: int64
                conditions:
                  type: array
                  items:
                    type: object
                    required:
                      - lastTransitionTime
                      - message
                      - reason
                      - status
                      - type
                    properties:
                      lastTransitionTime:
                        format: date-time
                        type: string
                      message:
                        maxLength: 32768
                        type: string
                      observedGeneration:
                        format: int64
                        minimum: 0
                        type: integer
                      reason:
                        maxLength: 1024
                        minLength: 1
                        pattern: '^[A-Za-z]([A-Za-z0-9_,:]*[A-Za-z0-9_])?$'
                        type: string
                      status:
                        enum:
                          - "True"
                          - "False"
                          - Unknown
                        type: string
                      type:
                        maxLength: 316
                        pattern: '^([a-z0-9]([-a-z0-9]*[a-z0-9])?(\.[a-z0-9]([-a-z0-9]*[a-z0-9])?)*/)?(([A-Za-z0-9][-A-Za-z0-9_.]*)?[A-Za-z0-9])$'
                        type: string
      subresources:
        status: {}
      additionalPrinterColumns:
        - name: URL
          type: string
          jsonPath: .spec.url
        - name: Replicas
          type: integer
          jsonPath: .spec.replicas
        - name: Ready
          type: integer
          jsonPath: .status.readyReplicas
        - name: Age
          type: date
          jsonPath: .metadata.creationTimestamp
EOF

echo ""
echo "Work directory : $WORK"
echo ""
echo "Reference CRD  : $WORK/config/crd/bases/dojo.io_websites.yaml"
echo "Type stub      : $WORK/api/v1/website_types.go"
echo ""
echo "Option A (with controller-gen):"
echo "  1. Edit $WORK/api/v1/website_types.go — add the kubebuilder validation markers"
echo "  2. cd $WORK && controller-gen crd:trivialVersions=true paths=./api/v1/... output:crd:dir=config/crd/bases"
echo "  3. kubectl apply -f $WORK/config/crd/bases/"
echo ""
echo "Option B (without controller-gen):"
echo "  1. Study $WORK/config/crd/bases/dojo.io_websites.yaml to understand the schema"
echo "  2. kubectl apply -f $WORK/config/crd/bases/"
echo ""
echo "Then run: bash courses/course-50-k8s-operators/challenges/01-define-a-crd/verify.sh"
