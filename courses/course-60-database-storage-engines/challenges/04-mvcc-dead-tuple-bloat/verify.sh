#!/usr/bin/env bash
set -uo pipefail
fail() { echo "FAIL: $1" >&2; exit 1; }

NAMESPACE="dojo-mvcc-vacuum"

kubectl get namespace "$NAMESPACE" > /dev/null 2>&1 || fail "Namespace $NAMESPACE not found — run setup.sh first"
kubectl get deploy postgres-mvcc -n "$NAMESPACE" > /dev/null 2>&1 || fail "Deployment postgres-mvcc not found — run setup.sh first"

DEAD=$(kubectl exec -n "$NAMESPACE" deploy/postgres-mvcc -- \
  psql -U postgres -d mvccdb -t -A -c \
  "SELECT n_dead_tup FROM pg_stat_all_tables WHERE relname='counters';" 2>/dev/null | tr -d '[:space:]')

[ -n "$DEAD" ] || fail "Could not query n_dead_tup — is the pod running and table 'counters' created?"

[ "$DEAD" = "0" ] || fail "n_dead_tup=$DEAD is not zero — run: kubectl exec -n $NAMESPACE deploy/postgres-mvcc -- psql -U postgres -d mvccdb -c 'VACUUM ANALYZE counters;'"

LIVE=$(kubectl exec -n "$NAMESPACE" deploy/postgres-mvcc -- \
  psql -U postgres -d mvccdb -t -A -c \
  "SELECT n_live_tup FROM pg_stat_all_tables WHERE relname='counters';" 2>/dev/null | tr -d '[:space:]')

[ "$LIVE" = "1000" ] || fail "Expected 1000 live tuples after vacuum, got $LIVE — the table data may be corrupt"

echo 'KUBE{dead_tuples_vacuumed_to_zero}'
