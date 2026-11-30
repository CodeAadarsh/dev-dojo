#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

NAMESPACE="dojo-wal-recovery"
WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/03-wal-crash-recovery"
ANSWERS="$WORK_DIR/answers.txt"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"
kubectl get deploy postgres-wal -n "$NAMESPACE" > /dev/null 2>&1 || fail "Deployment postgres-wal not found in $NAMESPACE"

[ -f "$ANSWERS" ] || fail "answers.txt not found at $ANSWERS — write your answer first"

USER_COUNT=$(grep '^recovered_row_count=' "$ANSWERS" | head -1 | cut -d= -f2 | tr -d '[:space:]')
[ -n "$USER_COUNT" ] || fail "answers.txt missing 'recovered_row_count=N' line"

ACTUAL_COUNT=$(kubectl exec -n "$NAMESPACE" deploy/postgres-wal -- \
  psql -U postgres -d recoverydb -t -A -c "SELECT COUNT(*) FROM events;" 2>/dev/null | tr -d '[:space:]')

[ -n "$ACTUAL_COUNT" ] || fail "Could not query row count from postgres — is the pod running?"
[ "$USER_COUNT" = "$ACTUAL_COUNT" ] || fail "recovered_row_count=$USER_COUNT is wrong (actual: $ACTUAL_COUNT)"
[ "$ACTUAL_COUNT" = "100" ] || fail "Expected 100 committed rows after WAL recovery, got $ACTUAL_COUNT — the uncommitted transaction should have been rolled back"

echo 'KUBE{wal_replay_recovered_committed_rows}'
