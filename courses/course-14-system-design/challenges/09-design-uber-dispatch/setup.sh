#!/usr/bin/env bash
# Plants the "Design Uber Dispatch" starter into the work directory.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/09-design-uber-dispatch"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Real-Time Ride Dispatch Design

<!--
  verify.sh checks:
    1. All five ## headings are present
    2. ## Geospatial Index mentions one of: geohash, S2, H3
    3. ## Driver State mentions: consistency (or consistent or concurrently)
-->

## Requirements

<!-- Functional: location updates, ride request, matching, offer/decline, trip lifecycle, surge, ETA.
     Non-functional: 500 ms match latency, 12 500 location writes/sec, 99.99% availability.
     Capacity: derive concurrent trips at steady state (5 000 req/min × 15 min avg = 75 000 concurrent). -->

## Geospatial Index

<!-- Why does a B-tree index on (lat, lng) fail for nearest-neighbor search?
     Name and explain one of: geohash, S2, H3.
     How does the chosen scheme enable fast radius search?
     How does Redis GEORADIUS (uses geohash internally) fit in?
     Hotspot handling: 10 000 drivers in 500m — how do you prevent one giant sorted set? -->

## Dispatch Loop

<!-- Step-by-step algorithm:
     1. Rider requests → lookup nearest N available drivers within R km
     2. Rank candidates (distance, rating, ETA)
     3. Offer to #1 driver via WebSocket; start 15s timer
     4. On accept: lock in trip; notify rider
     5. On decline or timeout: offer to #2 driver
     Driver state machine: OFFLINE → AVAILABLE → OFFERED → EN_ROUTE → IN_TRIP → AVAILABLE
     What happens if driver app goes offline mid-trip? -->

## Surge Pricing

<!-- How is surge calculated?
     Unit of geography: H3 cell, geohash tile, or other.
     Formula: supply/demand ratio → multiplier tiers.
     Recalculation frequency.
     How is multiplier shown to rider? (must confirm before booking)
     How does surge change driver behavior (drivers move toward high-surge cells)? -->

## Driver State

<!-- 50 000 drivers, N dispatch service instances.
     Problem: two instances both pick driver_123 as nearest available → double offer.
     Solution: how do you ensure exactly one dispatch instance "owns" a driver at a time?
     Mention consistency: what model do you use? (strong? optimistic lock? Redis NX?)
     What is the TTL on the lock and why?
     What happens if the dispatch instance crashes while holding the lock? -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections:"
echo "    ## Requirements"
echo "    ## Geospatial Index  (must name: geohash, S2, or H3)"
echo "    ## Dispatch Loop"
echo "    ## Surge Pricing"
echo "    ## Driver State      (must discuss consistency)"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/09-design-uber-dispatch/verify.sh"
