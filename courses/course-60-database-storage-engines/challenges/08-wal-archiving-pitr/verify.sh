#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

NAMESPACE="dojo-pitr"
WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/08-wal-archiving-pitr"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"
kubectl get deploy postgres-pitr -n "$NAMESPACE" > /dev/null 2>&1 || fail "Deployment postgres-pitr not found — run setup.sh first"

[ -f "$WORK_DIR/target_time.txt" ] || fail "target_time.txt not found — run setup.sh first"

TARGET_TIME=$(cat "$WORK_DIR/target_time.txt")
[ -n "$TARGET_TIME" ] || fail "target_time.txt is empty"

TOTAL_COUNT=$(kubectl exec -n "$NAMESPACE" deploy/postgres-pitr -- \
  psql -U postgres -d pitrdb -t -A -c "SELECT COUNT(*) FROM milestones;" \
  2>/dev/null | tr -d '[:space:]')

[ -n "$TOTAL_COUNT" ] || fail "Could not query milestones — is the pod running?"

BEFORE_COUNT=$(kubectl exec -n "$NAMESPACE" deploy/postgres-pitr -- \
  psql -U postgres -d pitrdb -t -A -c "SELECT COUNT(*) FROM milestones WHERE label='before-pitr';" \
  2>/dev/null | tr -d '[:space:]')

AFTER_COUNT=$(kubectl exec -n "$NAMESPACE" deploy/postgres-pitr -- \
  psql -U postgres -d pitrdb -t -A -c "SELECT COUNT(*) FROM milestones WHERE label='after-pitr';" \
  2>/dev/null | tr -d '[:space:]')

[ "$BEFORE_COUNT" = "100" ] || fail "Expected 100 'before-pitr' rows but found $BEFORE_COUNT — PITR target may be wrong"
[ "$AFTER_COUNT" = "0" ]    || fail "Found $AFTER_COUNT 'after-pitr' rows — recovery did not stop at the target time (or PITR was not performed)"
[ "$TOTAL_COUNT" = "100" ]  || fail "Expected exactly 100 total rows after PITR but found $TOTAL_COUNT"

echo 'KUBE{pitr_restored_to_target_timestamp}'
