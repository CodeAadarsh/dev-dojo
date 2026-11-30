#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/sre-interview/08-sre-system-design-rubric"

echo "==> Setting up: SRE System Design Rubric"

mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/prompt.txt" << 'EOF'
SRE SYSTEM DESIGN INTERVIEW PROMPT
===================================

Design a 99.99% available payment gateway capable of handling 1M TPS peak throughput.

Constraints:
  - Multi-region deployment (at least 2 active regions)
  - P99 transaction latency < 500ms (end-to-end, including bank API)
  - Zero data loss for committed transactions
  - RBI compliance: data localized to India
  - 10-year transaction retention for audit

Your design document should cover:
  1. Capacity planning (traffic estimation, storage sizing)
  2. Failure modes (what breaks, user impact, mitigation)
  3. SLOs (specific, measurable targets)
  4. Reliability mechanisms (idempotency, circuit breakers, retries, multi-region)
  5. Observability (metrics, alerts, dashboards)

Time box: 45 minutes (as in an actual interview)
EOF

# Hints file (contains the flag) — will be revealed by unlock_hints.sh
cat > "$WORK_DIR/.hints_locked.txt" << 'EOF'
SRE SYSTEM DESIGN RUBRIC — GRADING NOTES
==========================================

Capacity Planning (20 points):
  - 1M TPS × avg request = ? bytes/second ingested
  - 10-year storage math shown
  - Peak vs average traffic accounted for

Failure Modes (20 points):
  - Bank API failure → circuit breaker + retry queue
  - Database primary failure → automatic failover, RPO < 5s
  - Region outage → traffic shifts to secondary region in < 30s
  - DDoS / traffic spike → rate limiting + auto-scaling
  - Fraud service slow → circuit breaker + risk-scored bypass

SLOs (20 points):
  - Initiation success rate: 99.9% per 30-day window
  - Settlement completion rate: 99.99% per 30-day window
  - P99 initiation latency: < 200ms (excluding bank API)
  - P99 end-to-end latency: < 500ms

Reliability Mechanisms (20 points):
  - Idempotency keys on all write operations
  - Circuit breakers on bank API, fraud service, notification service
  - Exponential backoff with jitter (max 4 retries, 32s cap)
  - Active-active multi-region with consistent hash routing
  - Event sourcing for transaction state machine

Observability (20 points):
  - Four golden signals instrumented on every service
  - Multi-window burn rate alerting on transaction SLOs
  - Distributed tracing end-to-end (Tempo/Jaeger)
  - Real-time fraud detection dashboard
  - Per-bank API latency and error rate monitoring

FLAG: KUBE{system_design_capacity_failure_modes_slos_all_present}
EOF

cat > "$WORK_DIR/unlock_hints.sh" << 'SHEOF'
#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$HOME/.kube-dojo-work/sre-interview/08-sre-system-design-rubric"
DOC="$WORK_DIR/design_doc.md"
fail() { echo "FAIL: $1" >&2; exit 1; }
pass() { echo "    [PASS] $1"; }

echo "==> Checking design_doc.md..."

[ -f "$DOC" ] || fail "design_doc.md not found at $DOC — write your design document first"
pass "design_doc.md exists"

grep -q "## Capacity Planning" "$DOC" || fail "Required section '## Capacity Planning' missing"
pass "Section: Capacity Planning present"

grep -q "## Failure Modes" "$DOC" || fail "Required section '## Failure Modes' missing"
pass "Section: Failure Modes present"

grep -q "## SLOs" "$DOC" || fail "Required section '## SLOs' missing"
pass "Section: SLOs present"

grep -q "## Reliability Mechanisms" "$DOC" || fail "Required section '## Reliability Mechanisms' missing"
pass "Section: Reliability Mechanisms present"

grep -q "## Observability" "$DOC" || fail "Required section '## Observability' missing"
pass "Section: Observability present"

echo ""
echo "==> All sections present. Unlocking hints..."
echo ""
cat "$WORK_DIR/.hints_locked.txt"
SHEOF

chmod +x "$WORK_DIR/unlock_hints.sh"

echo ""
echo "==> Setup complete."
echo "    Work directory: $WORK_DIR"
echo "    Read the prompt: cat $WORK_DIR/prompt.txt"
echo ""
echo "    Write your design doc at: $WORK_DIR/design_doc.md"
echo "    Required sections: ## Capacity Planning, ## Failure Modes,"
echo "                        ## SLOs, ## Reliability Mechanisms, ## Observability"
echo ""
echo "    When done, run: bash $WORK_DIR/unlock_hints.sh"
