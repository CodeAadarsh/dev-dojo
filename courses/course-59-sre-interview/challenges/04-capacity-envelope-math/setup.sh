#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/sre-interview/04-capacity-envelope-math"

echo "==> Setting up: Capacity Envelope Math"

mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/scenario.txt" << 'EOF'
SCENARIO: User Event Analytics System Storage Design

Requirements:
  - 100 million users
  - 50 events per user per day (page views, clicks, API calls)
  - Retain events for 90 days
  - Event record size: 200 bytes per event (structured JSON)
  - Compression ratio: 2:1 (conservative, mixed text/binary fields)
  - Replication factor: 3 (standard distributed storage)

Task:
  Calculate the total storage required (in TB) for this system.
  Write your calculation in capacity_plan.md with the required sections.

Required sections in capacity_plan.md:
  ## Daily Event Volume
  ## Raw Storage (90 days)
  ## Compressed Storage
  ## Replicated Storage
  ## Total With Headroom

The correct final answer is 135 TB.
EOF

echo ""
echo "==> Setup complete."
echo "    Work directory: $WORK_DIR"
echo "    Scenario file: $WORK_DIR/scenario.txt"
echo ""
echo "    Read scenario.txt, do the math, write capacity_plan.md"
echo "    with all required sections and final answer of 135 TB."
echo "    Then run: bash verify.sh"
