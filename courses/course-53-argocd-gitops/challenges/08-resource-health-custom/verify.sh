#!/usr/bin/env bash
# verify.sh for 08-resource-health-custom
# Checks that argocd-cm has a resource.customizations.health.dojo.io_DojoApp entry
# with a valid Lua script that handles at least Running and Failed/Degraded phases.
set -uo pipefail

NS="dojo-argocd"
CM="argocd-cm"
CUSTOM_KEY="resource.customizations.health.dojo.io_DojoApp"

fail() { echo "FAIL: $1" >&2; exit 1; }

command -v kubectl >/dev/null 2>&1 || fail "kubectl not found"

ctx=$(kubectl config current-context 2>/dev/null || echo "none")
if [ "$ctx" != "kind-dojo" ]; then
  echo "WARNING: current context is '$ctx', expected 'kind-dojo'"
fi

# ── Check 1: argocd-cm exists ─────────────────────────────────────────────────
echo "[1/5] Checking argocd-cm exists in ${NS}..."
kubectl get cm "$CM" -n "$NS" >/dev/null 2>&1 || \
  fail "argocd-cm not found — run setup.sh first"
echo "    argocd-cm found"

# ── Check 2: resource.customizations.health.dojo.io_DojoApp key exists ────────
echo "[2/5] Checking resource.customizations.health.dojo.io_DojoApp key exists..."
lua_script=$(kubectl get cm "$CM" -n "$NS" \
  -o jsonpath="{.data.resource\.customizations\.health\.dojo\.io_DojoApp}" 2>/dev/null || echo "")
[ -n "$lua_script" ] || \
  fail "argocd-cm has no '${CUSTOM_KEY}' key. Add a Lua health check script for the DojoApp CRD."
echo "    resource.customizations.health.dojo.io_DojoApp key found"

# ── Check 3: Lua script is non-trivial (more than 2 lines) ────────────────────
echo "[3/5] Checking Lua script is not empty or trivial..."
line_count=$(echo "$lua_script" | wc -l | tr -d ' ')
[ "$line_count" -ge 3 ] || \
  fail "Lua script is only ${line_count} lines — it must implement phase-based health logic (minimum 3 lines expected)"
echo "    Lua script has ${line_count} lines"

# ── Check 4: Lua script handles the Running phase → Healthy ──────────────────
echo "[4/5] Checking Lua script handles 'Running' phase → Healthy..."
echo "$lua_script" | grep -qi "Running\|running" || \
  fail "Lua script does not reference 'Running' phase. Implement: if phase == 'Running' then hs.status = 'Healthy' end"
echo "$lua_script" | grep -qi "Healthy\|healthy" || \
  fail "Lua script does not set 'Healthy' status. The script must set hs.status = 'Healthy' for healthy resources."
echo "    Running → Healthy mapping found in Lua script"

# ── Check 5: Lua script handles failure phases → Degraded ────────────────────
echo "[5/5] Checking Lua script handles failure phases (Failed/Degraded) → Degraded..."
echo "$lua_script" | grep -qiE "Failed|Degraded" || \
  fail "Lua script does not reference 'Failed' or 'Degraded' phase. The script must set hs.status = 'Degraded' for unhealthy resources."
echo "    Failure phase → Degraded mapping found in Lua script"

echo ""
echo "All checks passed. Submit this flag in the platform:"
echo ""
echo 'KUBE{custom_lua_health_check_extends_argocd}'
