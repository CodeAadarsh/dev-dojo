#!/usr/bin/env bash
# Plants the "Design a Metrics TSDB" starter into the work directory.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/12-design-a-metrics-tsdb"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Time-Series Metrics Store Design (Prometheus/Mimir-style)

<!--
  verify.sh checks:
    1. All five ## headings are present
    2. ## Compression mentions: (gorilla OR xor) AND delta
    3. ## Data Model mentions: cardinality OR label
    4. ## Ingest Path mentions: WAL OR head chunk
-->

## Requirements

<!-- Functional: ingest samples, label indexing, storage, PromQL query, downsampling, retention, cardinality limits.
     Non-functional: 666 667 samples/sec, ≥10:1 compression, ≤2s instant query, ≤8GB label index RAM.
     Capacity: derive compressed storage/day, 90-day retention size, label index RAM at 10M series. -->

## Data Model

<!-- A time series = metric name + label set (unique together = series identity / fingerprint).
     Inverted label index: label_key=value → set of series IDs (for fast label selector queries).
     Cardinality problem: what happens when a label has millions of unique values?
     Chunk layout: each series stored as a sequence of compressed chunks (e.g., 2h blocks).
     Why int64 for series ID (fingerprint of label set hash)? -->

## Compression

<!-- Gorilla (Facebook 2015): delta-of-delta for timestamps + XOR for values.
     Timestamps: delta = t[i] - t[i-1] ≈ scrape_interval (constant). delta-of-delta ≈ 0.
     Encode delta-of-delta in variable-length bits: 0 for exact interval, few bits for small deviation.
     Values: XOR(v[i], v[i-1]) → leading/trailing zeros stripped → 1.37 bytes/sample typical.
     Why is this so effective for metrics? (slowly-changing, regular intervals)
     Resulting compression ratio: ~12:1 vs raw 16 bytes/sample. -->

## Ingest Path

<!-- Remote Write → Distributor (hash-partition by series fingerprint) → Ingester.
     Ingester: writes to WAL first (durability), then to in-memory head chunks.
     WAL: write-ahead log on local disk — survives process crash; replayed on restart.
     Head chunk flush: every 2h (or configurable), flush compressed chunks to object store.
     Compaction: background process merges 2h blocks into 24h blocks → better read performance.
     What happens if an ingester crashes before flushing? (WAL replay) -->

## Query Engine

<!-- PromQL query arrives at Query Frontend.
     Query Frontend: splits time range into sub-queries; caches results.
     Querier: for each sub-query:
       1. Label selector → series IDs (inverted index lookup)
       2. Series IDs → chunk references (in-memory head or object store blocks)
       3. Fetch chunks (parallel S3 GETs for block data)
       4. Decompress chunks, evaluate PromQL expression
     Fan-out: 10M series × label query returns subset — typical query touches 1K–100K series.
     Downsampling: for long range queries (> 7 days), use pre-aggregated 5-min resolution blocks. -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections:"
echo "    ## Requirements"
echo "    ## Data Model    (must mention: cardinality OR label)"
echo "    ## Compression   (must mention: gorilla OR xor, AND delta)"
echo "    ## Ingest Path   (must mention: WAL OR head chunk)"
echo "    ## Query Engine"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/12-design-a-metrics-tsdb/verify.sh"
