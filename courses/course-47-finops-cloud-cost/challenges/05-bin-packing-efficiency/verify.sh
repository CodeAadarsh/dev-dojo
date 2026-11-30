#!/usr/bin/env bash
# Verifier for "Bin-Packing Efficiency".
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-47/05-bin-packing-efficiency"
FLAG='KUBE{bin_pack_tight_nodes_win}'

fail() { echo "FAIL: $1"; exit 1; }

command -v python3 >/dev/null 2>&1 || fail "python3 not found in PATH"
[ -d "$WORK" ]             || fail "work directory missing — run setup.sh first"
[ -f "$WORK/pods.json" ]   || fail "pods.json missing — run setup.sh first"
[ -f "$WORK/nodes.json" ]  || fail "nodes.json missing — run setup.sh first"
[ -f "$WORK/packer.py" ]   || fail "packer.py not found — run setup.sh first"
[ -f "$WORK/checker.py" ]  || fail "checker.py not found — run setup.sh first"

echo "Running packer.py..."
cd "$WORK"
python3 packer.py || fail "packer.py exited with error — fix the script first"

[ -f "$WORK/allocation.json" ] || fail "packer.py did not produce allocation.json"

echo "Validating allocation.json..."
python3 checker.py || fail "checker found issues — see output above"

echo
echo "Bin-packing verified. Submit this flag in the platform:"
echo
echo "    $FLAG"
