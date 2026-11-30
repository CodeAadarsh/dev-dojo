#!/usr/bin/env bash
# Plants the "Design a Log Store" starter into the work directory.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/08-design-loki-log-storage"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Log Store Design (Loki-style)

<!--
  verify.sh checks:
    1. All five ## headings are present
    2. ## Label Index mentions: cardinality
    3. ## Label Index OR ## Architecture mentions: chunk OR object store
-->

## Requirements

<!-- Functional: ingest, label-based streams, LogQL query, tail, retention, multi-tenancy.
     Non-functional: throughput (100 GB/day), compression ratio, query P99, cardinality limits.
     Key design decision: labels index logs, content is not indexed — why? -->

## Capacity

<!-- Derive:
     - Raw 100 GB/day → compressed at 10:1 = 10 GB/day stored
     - Chunks/second: (10 GB/day / 1 MB per chunk) / 86400 = ? chunks/sec
     - Total storage for 90-day retention
     - Index size: 10 000 streams × 90 days × (entries per day)
     Show arithmetic. -->

## Architecture

<!-- Describe the ingest path: agent → distributor → ingester → object store.
     Query path: query frontend → querier → index → chunks → LogQL execution.
     What components are stateless (can restart freely)?
     What components are stateful (need graceful shutdown to flush)?  -->

## Label Index

<!-- What is a Loki label? What is a stream?
     What is indexed: label key-value pairs, not log content.
     Cardinality problem: what happens when a label has millions of unique values?
     Real examples of dangerous labels: pod_id, trace_id, user_id.
     Mitigation: structured log fields (JSON) vs labels; keep cardinality low. -->

## Query Path

<!-- How does a LogQL query execute step by step?
     Fan-out from query frontend to multiple queriers.
     Chunk fetching: index lookup → chunk refs → parallel fetch from object store.
     LogQL pipeline: label filter → line filter → parser → metric aggregation.
     Tail: WebSocket from client, ingester push for in-flight chunks. -->

## Retention

<!-- Per-tenant retention: how is it configured?
     Compaction: merging small chunks → larger chunks to reduce object store API calls.
     Tiering: hot tier (recent 30 days) on fast object store; cold tier (30-90 days) on cheaper storage.
     Deletion: table manager or compactor marks chunks for deletion after retention period. -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections:"
echo "    ## Requirements"
echo "    ## Capacity"
echo "    ## Architecture   (must describe ingest path)"
echo "    ## Label Index    (must mention: cardinality, chunk or object store)"
echo "    ## Query Path"
echo "    ## Retention"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/08-design-loki-log-storage/verify.sh"
