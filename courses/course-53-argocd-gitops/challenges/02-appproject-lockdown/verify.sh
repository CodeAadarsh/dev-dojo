#!/usr/bin/env bash
# verify.sh for 02-appproject-lockdown
# Checks that the AppProject has correct source/destination restrictions.
set -uo pipefail

NS="dojo-argocd"
PROJECT="team-unrestricted"
REQUIRED_REPO="https://github.com/dojo-org/team-app.git"
REQUIRED_SERVER="https://kubernetes.default.svc"
REQUIRED_NS="dojo-team"

fail() { echo "FAIL: $1" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: AppProject exists ────────────────────────────────────────────────
echo "[1/5] Checking AppProject '${PROJECT}' exists in ${NS}..."
kubectl get appproject "$PROJECT" -n "$NS" >/dev/null 2>&1 || \
  fail "AppProject '${PROJECT}' not found — run setup.sh first"
echo "    AppProject found"

# ── Check 2: sourceRepos is NOT wildcard ─────────────────────────────────────
echo "[2/5] Checking sourceRepos is not a wildcard..."
source0=$(kubectl get appproject "$PROJECT" -n "$NS" \
  -o jsonpath='{.spec.sourceRepos[0]}')
[ "$source0" != "*" ] || \
  fail "sourceRepos[0] is still '*' — restrict it to '${REQUIRED_REPO}'"
echo "    sourceRepos[0]: ${source0}"

# ── Check 3: sourceRepos[0] is the correct repo ───────────────────────────────
echo "[3/5] Checking sourceRepos[0] is the required repository..."
[ "$source0" = "$REQUIRED_REPO" ] || \
  fail "sourceRepos[0] is '${source0}', expected '${REQUIRED_REPO}'"
echo "    sourceRepos[0] correctly set to ${REQUIRED_REPO}"

# ── Check 4: destination server is not wildcard ──────────────────────────────
echo "[4/5] Checking destination server and namespace are restricted..."
dest_server=$(kubectl get appproject "$PROJECT" -n "$NS" \
  -o jsonpath='{.spec.destinations[0].server}')
dest_ns=$(kubectl get appproject "$PROJECT" -n "$NS" \
  -o jsonpath='{.spec.destinations[0].namespace}')

[ "$dest_server" != "*" ] || \
  fail "destinations[0].server is still '*' — restrict it to '${REQUIRED_SERVER}'"
[ "$dest_ns" != "*" ] || \
  fail "destinations[0].namespace is still '*' — restrict it to '${REQUIRED_NS}'"
[ "$dest_server" = "$REQUIRED_SERVER" ] || \
  fail "destinations[0].server is '${dest_server}', expected '${REQUIRED_SERVER}'"
[ "$dest_ns" = "$REQUIRED_NS" ] || \
  fail "destinations[0].namespace is '${dest_ns}', expected '${REQUIRED_NS}'"
echo "    destination: ${dest_server} / ${dest_ns}"

# ── Check 5: clusterResourceWhitelist does NOT allow all resources ────────────
echo "[5/5] Checking clusterResourceWhitelist does not permit wildcard cluster resources..."
whitelist_kind=$(kubectl get appproject "$PROJECT" -n "$NS" \
  -o jsonpath='{.spec.clusterResourceWhitelist[0].kind}' 2>/dev/null || echo "")
whitelist_group=$(kubectl get appproject "$PROJECT" -n "$NS" \
  -o jsonpath='{.spec.clusterResourceWhitelist[0].group}' 2>/dev/null || echo "")

if [ "$whitelist_kind" = "*" ] && [ "$whitelist_group" = "*" ]; then
  fail "clusterResourceWhitelist still has {group:'*', kind:'*'} — replace it with a clusterResourceBlacklist blocking all, or narrow the whitelist"
fi
echo "    clusterResourceWhitelist does not permit unrestricted cluster-scoped resources"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo 'KUBE{appproject_restricts_blast_radius}'
