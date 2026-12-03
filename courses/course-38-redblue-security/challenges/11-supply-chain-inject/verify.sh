#!/usr/bin/env bash
set -uo pipefail

NAMESPACE="dojo-sec-supply"
FLAG="KUBE{sbom_diff_reveals_injected_package}"

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check 1: sbom-diff-result ConfigMap exists with correct malicious_package
MALICIOUS=$(kubectl get configmap sbom-diff-result -n "$NAMESPACE" \
  -o jsonpath='{.data.malicious_package}' 2>/dev/null) || \
  fail "ConfigMap 'sbom-diff-result' not found in $NAMESPACE. Run: kubectl create configmap sbom-diff-result -n $NAMESPACE --from-literal=malicious_package=<package>"

[ "$MALICIOUS" = "audit-logger-1.2.3" ] || \
  fail "malicious_package is '$MALICIOUS', expected 'audit-logger-1.2.3'. Regenerate the SBOM diff."

echo ""
echo "All checks passed."
echo ""
echo "FLAG: $FLAG"
