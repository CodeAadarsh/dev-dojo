# Solution — Design a Social News Feed

The flag is `KUBE{hybrid_fanout_tames_celebrities}`.

---

## Capacity (derived)

```
DAU                     = 50 000 000
Posts/day               = 50 000 000 × 2 = 100 000 000
Posts/sec               = 100 000 000 / 86 400 = 1 157 posts/sec

Fan-out writes/sec (pure push, avg 300 followers):
  = 1 157 × 300 = 347 100 feed writes/sec

Feed reads/sec:
  DAU/day, avg 10 feed opens/day each = 500 000 000 / 86 400 = 5 787 reads/sec

Feed cache storage (top-50 posts per user):
  50 000 000 users × 50 entries × (8 bytes post_id + 8 bytes timestamp) = 8 TB
  With Redis hash overhead (~100 bytes/entry): 50 000 000 × 50 × 100 = 250 GB Redis RAM
  → Use Redis cluster with 3-node replication, sharded by user_id

Celebrity post fan-out at 50M followers:
  1 post × 50 000 000 writes = 50 000 000 Redis operations
  At 100 000 Redis ops/sec = 500 seconds = 8+ minutes of backlog  ← THE FAILURE MODE
```

---

## Architecture

```
  Client
    |  POST /posts
    v
  Post Service ──→ PostgreSQL (posts table, permanent store)
                └──→ Kafka: post.created event

  Kafka consumers (Fanout Service, N workers):
    if poster.follower_count < 10 000:
      for each follower: LPUSH feed:{follower_id} post_id; LTRIM feed:{follower_id} 0 499
    else:
      skip (celebrity — handled at read time)

  Feed Service (read path):
    1. LRANGE feed:{user_id} 0 19  → precomputed post_ids
    2. For each celebrity the user follows:
       LRANGE post:{celebrity_id}:recent 0 9  → celebrity's recent post_ids
    3. Merge sort all post_ids by timestamp (k-way merge, k ≤ follows)
    4. Enrich: for each post_id, fetch post data from Post Cache (Redis) or Post Service
    5. Apply ranking if enabled; return paginated results with cursor
```

**Data stores:**
- **PostgreSQL** — source of truth for posts and social graph (follows table).
- **Redis** — feed cache (`feed:{user_id}` as a sorted set or list); post cache; celebrity recent posts.
- **Kafka** — decouples post creation from fanout; allows replaying failed fan-outs.

---

## Feed Generation

### Fan-out-on-write (push model)

When a user posts:
1. Write to PostgreSQL (permanent store).
2. Publish `post.created` event to Kafka.
3. Fanout workers consume event, look up follower list, and for each follower:
   `LPUSH feed:{follower_id} {post_id}` and `LTRIM feed:{follower_id} 0 499` (keep last 500).

**Read path:** `LRANGE feed:{user_id} 0 19` — single O(1) Redis call. P99 feed load: < 10 ms.

**Write path:** O(follower_count) Redis writes per post. At 300 followers: 347 100 writes/sec total — manageable across a Redis cluster.

### Fan-out-on-read (pull model)

When user loads their feed:
1. Look up all followees from the social graph.
2. For each followee, fetch their recent posts.
3. K-way merge-sort, paginate, return.

**Read path:** 300 parallel fetches + merge sort. At 300 ms budget: each sub-fetch ≤ 50 ms. Requires a hot post cache per user.

**Write path:** O(1) — just write to the author's post store.

**Tradeoff summary:**

| Strategy | Write cost | Read cost | Celebrity-safe? |
|----------|-----------|-----------|-----------------|
| Fan-out-on-write | O(followers) | O(1) | No — 50M writes |
| Fan-out-on-read | O(1) | O(follows) | Yes |
| Hybrid | O(followers < threshold) | O(1) + O(celebrity follows) | Yes |

---

## Celebrity Problem

**Definition:** A user whose `follower_count ≥ T` (threshold). Pure fan-out-on-write causes T Redis writes per post. At T = 50 000 000, this is catastrophic.

**The outage:** A celebrity with 50M followers posted after 3 months of inactivity. The fanout queue accumulated 50M jobs. Fanout workers process 300K jobs/sec → 50M / 300K = 167 seconds backlog just for this one post. During those 2.8 minutes, followers couldn't see any new posts because the fanout queue was saturated.

**Hybrid approach:**

```python
if poster.follower_count < CELEBRITY_THRESHOLD:  # 10 000 by default
    # Fan-out-on-write: push to followers' feed caches
    for follower_id in graph.get_followers(poster_id):
        redis.lpush(f"feed:{follower_id}", post_id)
        redis.ltrim(f"feed:{follower_id}", 0, 499)
else:
    # Celebrity: only write to the author's own recent-posts list
    redis.lpush(f"post:{poster_id}:recent", post_id)
    redis.ltrim(f"post:{poster_id}:recent", 0, 99)
    # Followers will pull this at read time
```

**Threshold derivation:**
- Fanout worker capacity: 300K writes/sec across the cluster.
- Max acceptable fanout latency: 5 seconds.
- Max acceptable fanout writes: 300K × 5 = 1.5M writes per post.
- Threshold: `T = 1 500 000 / (1 / posts_per_celebrity_per_sec)`.
- Simpler: set threshold at 10K–50K and tune operationally.

**Read-time merge for celebrity posts:**
```python
def get_feed(user_id, cursor):
    # Precomputed feed for regular followees
    regular_post_ids = redis.lrange(f"feed:{user_id}", 0, 99)

    # Pull from celebrities the user follows
    celebrities = graph.get_celebrity_follows(user_id)  # typically 0-5 celebrities
    celebrity_post_ids = []
    for celeb_id in celebrities:
        ids = redis.lrange(f"post:{celeb_id}:recent", 0, 19)
        celebrity_post_ids.extend(ids)

    # K-way merge sort by timestamp
    all_ids = merge_sort_by_time(regular_post_ids + celebrity_post_ids)

    # Apply cursor, paginate, enrich, return
    return paginate(all_ids, cursor, page_size=20)
```

---

## Pagination

### Why offset fails

```sql
-- Page 1 at T=0:
SELECT * FROM feed_entries WHERE user_id=123 ORDER BY post_time DESC LIMIT 20 OFFSET 0
-- Returns posts [P1, P2, P3, ..., P20]

-- User scrolls. At T=2s, 15 new posts inserted above P1.
-- Page 2 at T=2s:
SELECT * FROM feed_entries WHERE user_id=123 ORDER BY post_time DESC LIMIT 20 OFFSET 20
-- Now OFFSET 20 starts at P6 (the offset shifted by 15 new posts).
-- Posts P1-P5 are skipped. Posts P6-P15 appear on BOTH page 1 and page 2.
```

### Cursor-based pagination

The cursor encodes the last-seen item's stable identifier:

```
cursor = base64_encode("{post_id}:{post_timestamp_unix_ms}")

Page 2 query:
SELECT * FROM feed_entries
WHERE user_id = 123
  AND (post_time, post_id) < (cursor.timestamp, cursor.post_id)
ORDER BY post_time DESC, post_id DESC
LIMIT 20
```

This is a **keyset pagination** query. The WHERE clause is a stable reference to a point in the sorted order. New posts inserted above the cursor don't shift the offset — they simply won't appear until the user refreshes from the top.

**What the cursor encodes:** `(post_time, post_id)` as a composite key. If two posts have the same timestamp (possible at scale), `post_id` as a tiebreaker ensures deterministic ordering.

---

## Failure modes

| Scenario | Effect | Fix |
|----------|--------|-----|
| Celebrity with 50M followers posts | Fanout queue saturates | Hybrid: celebrity posts → pull at read time |
| Redis node failure | Feed cache miss for affected users | Redis Cluster replication (factor 3); fall back to fan-out-on-read temporarily |
| Social graph service slow | Celebrity followee list fetch slow | Cache celebrity follow lists with 60s TTL; most users follow 0-5 celebrities |
| Fan-out lag for regular users | Posts appear in feed 30s late | Monitor Kafka consumer lag; scale fanout workers; alert on lag > 30s |

---

## What a staff engineer pushes back on

1. **"Can we just increase fanout worker count to handle celebrities?"** — At 50M followers and 1 157 posts/sec, fanout writes = 1 157 × 50M = 57.8 billion writes/sec during a celebrity spike. No horizontal scaling saves you. The architectural change (hybrid) is mandatory.

2. **"Why not keep all feeds in a single relational DB?"** — At 347 100 feed writes/sec and 5 787 reads/sec, the write path would OOM any single RDBMS. Redis sorted sets handle 500K+ ops/sec per shard. The data is ephemeral (feed entries expire after 7 days or 500 entries, whichever comes first) so durability is not required for the cache layer.

3. **"Can we rank the feed by engagement instead of chronological?"** — Yes, but ranking requires fetching more posts than the page size (you must rank 100 to return 20). This increases the cache working set and the fanout payload. Chronological is the right default; ranking is a personalization feature that requires a separate ML serving layer (not covered here).
