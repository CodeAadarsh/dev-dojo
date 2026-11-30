#!/usr/bin/env bash
# Plants the "Design a News Feed" starter into the work directory.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/10-design-a-news-feed"
mkdir -p "$WORK"

if [ ! -f "$WORK/design.md" ]; then
cat > "$WORK/design.md" << 'MDEOF'
# Social News Feed Design

<!--
  verify.sh checks:
    1. All five ## headings are present
    2. ## Feed Generation mentions: fanout (or fan-out)
    3. ## Celebrity Problem mentions: celebrity (or influencer) AND (hybrid OR fan-out-on-read)
    4. ## Pagination mentions: cursor
-->

## Requirements

<!-- Functional: post, follow/unfollow, news feed, pagination, ranking (bonus).
     Non-functional: 300ms P99 feed load, 5s post visibility for regular users, 99.99% availability.
     Capacity: 50M DAU, 2 posts/user/day = 100M posts/day.
     Derive: posts/sec, fanout writes/sec at 300 avg followers, storage for feed cache. -->

## Architecture

<!-- Components: post service, fanout service (Kafka consumers), feed cache (Redis),
     social graph service, media CDN.
     Data flow: POST /posts → Kafka event → fanout service → feed cache.
     READ /feed → feed service → merge (precomputed + celebrity pulls). -->

## Feed Generation

<!-- Explain fan-out-on-write (push): post → write to N follower caches.
     Explain fan-out-on-read (pull): feed load → fetch from each followee.
     Tradeoffs: write path cost vs read path cost.
     Which is better for most users? Which breaks for celebrities? -->

## Celebrity Problem

<!-- Why does pure fanout-on-write fail for a user with 50M followers?
     The hybrid approach: regular users (< N followers) = push; celebrities = pull at read time.
     What threshold N makes sense? Derive from your capacity math.
     How does the feed service merge precomputed + celebrity posts? -->

## Pagination

<!-- Why offset-based pagination is broken for feeds (new posts inserted above page 1 shift offsets).
     Cursor-based pagination: what the cursor encodes (post_id + timestamp).
     How the WHERE clause uses the cursor for the next page query.
     Stable results even as new posts arrive. -->
MDEOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : fill every section of design.md so verify.sh passes."
echo
echo "  Required sections:"
echo "    ## Requirements"
echo "    ## Architecture"
echo "    ## Feed Generation  (must mention: fanout)"
echo "    ## Celebrity Problem (must mention: celebrity AND hybrid or fan-out-on-read)"
echo "    ## Pagination       (must mention: cursor)"
echo
echo "Verify + flag  : bash courses/course-14-system-design/challenges/10-design-a-news-feed/verify.sh"
