# Design a Social News Feed

A principal engineer at a company similar to Instagram sends this to the design review channel: *"We just had a 15-minute feed outage. Root cause: a celebrity with 50M followers posted for the first time in 3 months. Our fan-out-on-write pipeline queued 50M write jobs for a single post and saturated the feed update workers for 12 minutes. The user's followers couldn't load their feed at all during this window. We need a design that doesn't have this failure mode."*

This is the classic **celebrity problem** — also called the **hotspot problem** or the **thundering herd at write time**. It is one of the most commonly asked Hard design questions at Atlassian, Twitter (now X), Meta, and LinkedIn.

## Context

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/10-design-a-news-feed/
└── design.md    # fill every required section
```

## Scale targets

Design for a service with:

| Metric | Value |
|--------|-------|
| DAU | 50 000 000 |
| Average follows per user | 300 |
| Posts per user per day | 2 |
| Average followers of regular user | 300 |
| Celebrity: followers | 50 000 000 (worst case: a single post fans out to everyone) |
| Feed page size | 20 posts |
| Feed load P99 latency | ≤ 300 ms |
| Post visibility SLA | Regular user's post visible in follower feeds within 5 seconds |

## Functional Requirements

1. **Post** — user creates a post (text + optional media attachment reference).
2. **Follow/unfollow** — build a social graph.
3. **News feed** — paginated, reverse-chronological (initially), showing posts from followed users.
4. **Feed ranking** — chronological is the baseline; ranking by engagement score is a bonus.
5. **Like / comment** — engagement actions (not the focus of this challenge — mention them briefly).

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Feed load latency | ≤ 300 ms P99 |
| Post fanout latency | ≤ 5 s for regular users; best-effort for celebrities |
| Availability | 99.99% |
| Read:write ratio | 100:1 (feed is read far more than written) |

## Capacity Estimation

Starting numbers:

| Parameter | Value |
|-----------|-------|
| DAU | 50 000 000 |
| Posts/day | 50 000 000 × 2 = 100 000 000 |
| Average post size (text) | 200 bytes |
| Average followers per post | 300 |
| Feed entries written per day (fanout-on-write) | 100 000 000 × 300 = 30 000 000 000 |

Derive: posts/sec, feed writes/sec, storage for feed cache (top-50 posts per user), bandwidth for feed reads.

## Mission

Write `design.md` with all five required sections.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional + capacity numbers |
| `## Architecture` | Components: post service, fanout service, feed cache, graph service; data flow |
| `## Feed Generation` | Fan-out-on-write explanation; fan-out-on-read explanation; tradeoffs of each |
| `## Celebrity Problem` | Why pure fan-out-on-write fails for celebrities; the hybrid approach; threshold for switching strategies |
| `## Pagination` | Why offset-based pagination fails for feeds; cursor-based pagination; what the cursor encodes |

### Key design decisions the verifier checks

Your `## Feed Generation` section must mention **fanout** (fan-out, fan out).

Your `## Celebrity Problem` section must mention **celebrity** or **influencer** AND either **hybrid** or **fan-out-on-read** (as the solution).

Your `## Pagination` section must mention **cursor**.

## The two fanout strategies

### Fan-out-on-write (push model)

When Alice posts, the fan-out service:
1. Looks up Alice's followers (social graph lookup).
2. For each follower, writes a `(post_id, timestamp)` entry to that follower's feed cache.

**Read path:** When Bob loads his feed, it's a single cache read. Feed load is O(1). Latency is excellent.

**Write path:** Alice posts → fan-out service writes to N followers' caches. For N=300, this is fast. For N=50M, this queues 50M write jobs and takes 12 minutes.

```
POST /post  →  Fan-out Service  →  Write to 50M feed caches  ← THE BOTTLENECK
                                   (12 minutes of backlog)
```

### Fan-out-on-read (pull model)

When Bob loads his feed:
1. Look up everyone Bob follows (social graph).
2. For each followee, fetch their recent posts.
3. Merge and sort all posts.

**Read path:** Bob loads feed → N graph lookups → N post fetches → sort. For N=300 follows, this is 300 parallel fetches. At 300 ms budget, each sub-fetch must complete in ~50 ms. Doable with caching, but complex.

**Write path:** Alice posts → one write to Alice's post store. No fanout at all. Write latency is O(1).

**But:** Bob loads his feed at peak time. His feed service must issue 300 parallel Redis reads and merge-sort 300 × 20 = 6 000 posts. If Bob follows a celebrity with 50M followers who also follows the celebrity, that celebrity's posts appear in Bob's merge but were fetched once (from the celebrity's cache), not once per follower. This is the efficiency gain.

### The hybrid approach

```
Regular users (followers < 10 000):  fan-out-on-write
  → their posts are pushed to followers' feed caches eagerly

Celebrity users (followers ≥ 10 000): fan-out-on-read
  → their posts are NOT pushed eagerly
  → when Bob loads his feed, the feed service explicitly fetches posts
     from each celebrity Bob follows and merges them in

Feed cache for Bob = (precomputed feed from regular followees)
                   ∪ (live-fetched posts from celebrity followees)
                   merged and sorted by timestamp
```

This bounds fanout cost: even a celebrity with 50M followers causes zero fan-out writes on post. The cost is paid at read time — but each Bob's feed load only fetches from Bob's own celebrity follows (typically ≤ 5), not from all 50M followers of that celebrity.

## Why cursor-based pagination is required

**Offset-based pagination:**
```
GET /feed?page=2&page_size=20
→ SELECT * FROM feed_entries ORDER BY post_time DESC LIMIT 20 OFFSET 20
```

Flaw: by the time you fetch page 2, 15 new posts may have been inserted above page 1. The offset skips some posts and duplicates others. At 100M posts/day, the feed changes in milliseconds. Offset pagination produces inconsistent results at any scale.

**Cursor-based pagination:**
```
GET /feed
→ returns 20 posts + cursor = {last_post_id, last_post_timestamp}

GET /feed?cursor={last_post_id}:{last_post_timestamp}
→ returns next 20 posts AFTER the cursor
→ SQL: WHERE (post_time, post_id) < (cursor.timestamp, cursor.post_id) ORDER BY post_time DESC
```

The cursor is a stable reference point. New posts inserted above the cursor don't affect the next page. The cursor encodes enough to reconstruct the exact position in the sorted order.

## Architecture sketch

```
  Client (mobile/web)
      |
      | GET /feed?cursor=...
      v
  ┌──────────────────┐
  │   Feed Service   │  (stateless, horizontally scaled)
  └────────┬─────────┘
           |  1. fetch precomputed feed (regular followees)
           |  2. fetch recent posts from celebrity followees (merge in)
     ┌─────┴──────┐
     v            v
  ┌──────────┐  ┌────────────────┐
  │  Feed    │  │  Post Service  │  (celebrity posts fetched here)
  │  Cache   │  │  + Post Cache  │
  │ (Redis)  │  └────────────────┘
  └──────────┘
       ^
       | fan-out-on-write (regular users only, followers < 10K)
  ┌────┴────────────┐
  │  Fanout Service │
  │  (Kafka consumers)
  └────────┬────────┘
           |
  ┌────────┴────────┐
  │  Post Service   │  POST /posts → Kafka: post.created event
  └─────────────────┘
```

## Why this question filters SDE-2 from SDE-3

SDE-2: "Use fan-out-on-write with a Redis list per user."
SDE-3: "Fan-out-on-write breaks for celebrities. Use a hybrid: regular users get push, celebrities get pull at read time. The cutoff threshold (10K followers) is a business decision based on the write amplification you can tolerate."

The interviewer's follow-up question is always: "What threshold do you use for 'celebrity'?" The answer reveals whether the candidate understands the actual write amplification math and can derive a threshold from capacity numbers, not just pattern-match the answer.

## Verify

```bash
bash courses/course-14-system-design/challenges/10-design-a-news-feed/verify.sh
```

All five sections + fanout mentioned + celebrity hybrid solution + cursor mentioned → flag printed.
