#!/usr/bin/env bash
# verify.sh — Challenge 08: Golden Path Database XRD
set -uo pipefail

NS=dojo-crossplane
CLAIM_NAME=my-golden-db
FLAG='KUBE{golden_path_database_claim_ready}'

fail() { echo "FAIL: $1" >&2; exit 1; }

# Check XRD is Established
kubectl get xrd xdatabases.platform.dojo.io >/dev/null 2>&1 \
  || fail "XRD 'xdatabases.platform.dojo.io' not found — create the CompositeResourceDefinition first"

XRD_ESTABLISHED=$(kubectl get xrd xdatabases.platform.dojo.io \
  -o jsonpath='{.status.conditions[?(@.type=="Established")].status}' 2>/dev/null)
[ "$XRD_ESTABLISHED" = "True" ] \
  || fail "XRD 'xdatabases.platform.dojo.io' not Established (${XRD_ESTABLISHED:-Unknown})"

# Check claim exists
kubectl -n "$NS" get databases.platform.dojo.io "$CLAIM_NAME" >/dev/null 2>&1 \
  || fail "Database claim '$CLAIM_NAME' not found in '$NS' — apply the claim"

# Check claim is Synced
CLAIM_SYNCED=$(kubectl -n "$NS" get databases.platform.dojo.io "$CLAIM_NAME" \
  -o jsonpath='{.status.conditions[?(@.type=="Synced")].status}' 2>/dev/null)
[ "$CLAIM_SYNCED" = "True" ] \
  || fail "Database claim '$CLAIM_NAME' is not Synced (${CLAIM_SYNCED:-Unknown}) — check the Composition"

# Check XR exists (claim is bound)
XR_NAME=$(kubectl -n "$NS" get databases.platform.dojo.io "$CLAIM_NAME" \
  -o jsonpath='{.spec.resourceRef.name}' 2>/dev/null)
[ -n "$XR_NAME" ] \
  || fail "Claim '$CLAIM_NAME' has no resourceRef — not yet bound to a composite resource"

# Check db-config ConfigMap
kubectl -n "$NS" get configmap "${CLAIM_NAME}-db-config" >/dev/null 2>&1 \
  || fail "ConfigMap '${CLAIM_NAME}-db-config' not found in '$NS' — Composition must create this Object"

# Check db-credentials Secret
kubectl -n "$NS" get secret "${CLAIM_NAME}-db-credentials" >/dev/null 2>&1 \
  || fail "Secret '${CLAIM_NAME}-db-credentials' not found in '$NS' — Composition must create this Object"

# Check username in credentials secret
USERNAME_B64=$(kubectl -n "$NS" get secret "${CLAIM_NAME}-db-credentials" \
  -o jsonpath='{.data.username}' 2>/dev/null)
[ -n "$USERNAME_B64" ] \
  || fail "Secret '${CLAIM_NAME}-db-credentials' has no 'username' key"

USERNAME=$(printf '%s' "$USERNAME_B64" | base64 -d 2>/dev/null)
[ "$USERNAME" = "dbadmin" ] \
  || fail "Secret username must be 'dbadmin' (found: '${USERNAME:-empty}')"

# Check db-status ConfigMap
kubectl -n "$NS" get configmap "${CLAIM_NAME}-db-status" >/dev/null 2>&1 \
  || fail "ConfigMap '${CLAIM_NAME}-db-status' not found in '$NS' — Composition must create this Object"

PROVISIONED=$(kubectl -n "$NS" get configmap "${CLAIM_NAME}-db-status" \
  -o jsonpath='{.data.provisioned}' 2>/dev/null)
[ "$PROVISIONED" = "true" ] \
  || fail "ConfigMap '${CLAIM_NAME}-db-status' must have data.provisioned=true (found: '${PROVISIONED:-unset}')"

# Check connection Secret exists
kubectl -n "$NS" get secret "${CLAIM_NAME}-conn" >/dev/null 2>&1 \
  || fail "Connection Secret '${CLAIM_NAME}-conn' not found in '$NS' — claim must specify writeConnectionSecretToRef.name=${CLAIM_NAME}-conn"

# Check connection Secret has required keys
HOST_B64=$(kubectl -n "$NS" get secret "${CLAIM_NAME}-conn" \
  -o jsonpath='{.data.host}' 2>/dev/null)
[ -n "$HOST_B64" ] \
  || fail "Connection Secret '${CLAIM_NAME}-conn' has no 'host' key — Composition must expose 'host' as a connection detail"

PORT_B64=$(kubectl -n "$NS" get secret "${CLAIM_NAME}-conn" \
  -o jsonpath='{.data.port}' 2>/dev/null)
[ -n "$PORT_B64" ] \
  || fail "Connection Secret '${CLAIM_NAME}-conn' has no 'port' key — Composition must expose 'port' as a connection detail"

CONN_USER_B64=$(kubectl -n "$NS" get secret "${CLAIM_NAME}-conn" \
  -o jsonpath='{.data.username}' 2>/dev/null)
[ -n "$CONN_USER_B64" ] \
  || fail "Connection Secret '${CLAIM_NAME}-conn' has no 'username' key — Composition must expose 'username' as a connection detail"

echo "OK XRD 'xdatabases.platform.dojo.io': Established=True"
echo "OK Claim '$CLAIM_NAME': Synced=True, bound to XR=$XR_NAME"
echo "OK ConfigMap '${CLAIM_NAME}-db-config': present"
echo "OK Secret '${CLAIM_NAME}-db-credentials': username=dbadmin"
echo "OK ConfigMap '${CLAIM_NAME}-db-status': provisioned=true"
echo "OK Connection Secret '${CLAIM_NAME}-conn': keys host, port, username present"
echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo "    $FLAG"
