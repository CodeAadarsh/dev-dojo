# Design a Real-Time Ride Dispatch System (Uber-style)

An Uber engineering blog post (2016, "Service-Oriented Architecture") describes the system that was rewritten from a monolith when Uber scaled from 10 cities to 100. The team that designed the geospatial matching engine had a single constraint: **match a rider to a driver in under 500ms, in any city, at any scale, even during New Year's Eve demand spikes.** The original naive approach — scan all online drivers and compute distance — broke at 50 000 concurrent drivers in a single city.

This is an Insane-difficulty challenge because the right answer requires three things the interview typically filters for at Staff level: knowledge of geospatial indexing schemes, understanding of distributed state consistency for moving entities, and reasoning about surge and hotspot dynamics.

## Context

`setup.sh` creates a work directory:

```
~/.kube-dojo-work/09-design-uber-dispatch/
└── design.md    # fill every required section
```

## Scale targets

Uber's actual numbers (from their public engineering blog):

| Metric | Value |
|--------|-------|
| Cities | 10 000+ |
| Trips/day | 25 000 000 |
| Concurrent drivers (peak, global) | 5 000 000 |
| Driver location update frequency | every 4 seconds |
| Match latency target | ≤ 500 ms P99 |
| Surge recalculation frequency | every 60 seconds per H3 cell |
| Dispatch retries on driver decline | up to 3 |

Design for a **single large city** at peak: 50 000 concurrent drivers, 5 000 ride requests/minute, 500 ms match SLA.

## Functional Requirements

1. **Driver location updates** — driver apps push GPS coordinates every 4 seconds.
2. **Ride request** — rider requests a pickup from their GPS coordinates.
3. **Matching** — find the nearest available driver within N km; send dispatch offer.
4. **Driver accept/decline** — driver has 15 seconds to accept; on decline, offer next candidate.
5. **Trip lifecycle** — REQUESTED → MATCHED → DRIVER_EN_ROUTE → ARRIVED → IN_PROGRESS → COMPLETED.
6. **Surge pricing** — when supply < demand in a geographic cell, multiply base fare; display multiplier to rider before booking.
7. **ETA** — estimated arrival time shown to rider before they book.

## Non-Functional Requirements

| Property | Target |
|----------|--------|
| Match latency | ≤ 500 ms P99 |
| Location write throughput | 50 000 drivers × 1/4 Hz = 12 500 writes/sec |
| Concurrent ride requests | 5 000/minute = 83/sec |
| Availability | 99.99% |
| Geographic hotspot handling | New Year's Eve downtown: 10× normal driver density in 1 km² |

## Capacity Estimation

Starting numbers:

| Parameter | Value |
|-----------|-------|
| Concurrent drivers (single city, peak) | 50 000 |
| Location update interval | 4 seconds |
| GPS record size | 64 bytes (driver_id, lat, lng, heading, speed, timestamp) |
| Ride requests/minute | 5 000 |
| Avg trip duration | 15 minutes |
| Surge cells per city | ~500 H3 hexagons at resolution 7 |

Derive: location write throughput (writes/sec), location write bandwidth (KB/s), storage for active driver locations, number of concurrent trips (at steady state), surge recalculation rate.

## Mission

Write `design.md` with all five required sections.

### Required sections

| Section heading | What a strong answer covers |
|-----------------|-----------------------------|
| `## Requirements` | Functional + non-functional + capacity numbers derived |
| `## Geospatial Index` | How you index driver locations for proximity search; at least one of: geohash, S2, H3; why a naive linear scan fails at 50K drivers |
| `## Dispatch Loop` | The matching algorithm step-by-step; driver state machine; offer/decline flow; timeout handling |
| `## Surge Pricing` | How surge is computed (supply/demand ratio per geographic cell); when it triggers; how it's displayed |
| `## Driver State` | How driver availability is tracked consistently across N dispatch service instances; what consistency model; what breaks if two instances think the same driver is available |

### Key design decisions the verifier checks

Your `## Geospatial Index` section must name at least one of: **geohash**, **S2**, **H3**.

Your `## Driver State` section must discuss **consistency** (what happens when two dispatch nodes attempt to offer the same driver to two different riders simultaneously).

## The core challenge: geospatial proximity at scale

A naive implementation:
```
1. SELECT * FROM drivers WHERE status='AVAILABLE'          -- returns 50 000 rows
2. For each driver: compute haversine_distance(rider, driver)
3. Sort by distance, pick the nearest
```

At 50 000 drivers and 83 ride requests/second, this is 50 000 × 83 = 4 150 000 distance computations per second. With a single-threaded execution model, this is around 50ms per request if each comparison takes 1 µs — but that's optimistic. In practice, the DB scan alone takes 200+ ms. At SDE-2, the solution is *add an index*. At SDE-3, you need to know **which kind** and why the standard B-tree index doesn't help here.

## Why a standard B-tree index on (lat, lng) fails

B-tree indexes on (lat, lng) can filter by bounding box (`WHERE lat BETWEEN ? AND ? AND lng BETWEEN ? AND ?`), but they cannot answer "find the K nearest points to (lat₀, lng₀)" efficiently. A bounding-box query returns too many false positives (corners of the box that are far away), and there's no natural sort order that maps to geographic proximity.

The correct approach is a **space-filling curve** (geohash/S2/H3) that maps 2D coordinates to a 1D key such that nearby points have similar keys. This lets you do an index scan on the 1D key space and get approximate proximity.

## The three geospatial indexing approaches

```
Geohash:
  - Encode (lat, lng) as a base-32 string where longer prefix = more precise
  - "ttmf" covers ~40 km × 20 km; "ttmfp" covers ~5 km × 5 km
  - Proximity search: check the cell and 8 adjacent cells
  - Flaw: cells are rectangles; boundaries create edge cases;
    cells vary in size across latitudes

S2 (Google):
  - Project Earth's sphere onto a cube; subdivide each face recursively into cells
  - Cells are roughly square at all latitudes; hierarchy has 31 levels
  - Level 13 ≈ 1.3 km × 1.3 km; level 15 ≈ 325m × 325m
  - Used by Uber in production (H3 came later)

H3 (Uber, open source):
  - Hexagonal hierarchical grid; 15 resolution levels
  - Resolution 7: ~1.3 km hexagons; ~86 000 cells worldwide
  - Hexagons have equal distances to all 6 neighbors (unlike squares where
    corners are √2× farther than edges)
  - Used by Uber for surge pricing cells; now their standard for dispatch
```

## Architecture sketch

```
  Driver App                    Rider App
     |                              |
     | GPS update (every 4s)        | POST /rides/request
     v                              v
  ┌─────────────────┐        ┌─────────────────┐
  │ Location Service│        │  Ride Service   │
  │ (stateless)     │        │  (stateless)    │
  └────────┬────────┘        └────────┬────────┘
           │                          │
           │ write driver location    │ lookup + dispatch
           v                          v
  ┌──────────────────────────────────────────────┐
  │            Redis Cluster                      │
  │  GEOADD drivers:available <lng> <lat> <id>   │
  │  GEORADIUS drivers:available 77.59 12.97 2km │
  │  HSET driver:{id} status available           │
  └──────────────────────────────────────────────┘
           |                           |
           |                     ┌─────┴──────┐
           |                     │  Dispatch  │
           |                     │  Service   │
           |                     └──────┬─────┘
           |                            |  offer via WebSocket
           |                            v
           +──────────────── Driver App (accept/decline)
```

## The driver state problem

Two dispatch service instances (D1 and D2) both respond to ride requests simultaneously. Both call `GEORADIUS` and get driver_123 as the nearest available driver. Both send an offer to driver_123 at the same time. Driver_123 sees two offers and accepts the first. D2's offer is accepted by no one — the trip is never started.

The fix: **optimistic locking via Redis SET NX (set-if-not-exists):**
```
D1: SET dispatch:lock:driver_123 ride_456 NX EX 30   → OK (D1 wins the lock)
D2: SET dispatch:lock:driver_123 ride_789 NX EX 30   → nil (D2 loses; picks next driver)
```

This is a Redis distributed lock. The 30-second TTL is the driver offer window (15s) plus safety margin. If D1 crashes without releasing the lock, it auto-expires.

## Surge pricing mechanics

```
Every 60 seconds, for each H3 cell at resolution 7:
  supply  = COUNT(available drivers whose location is in this cell)
  demand  = COUNT(pending ride requests whose pickup is in this cell)
            + 0.3 × (trips completed in this cell in last 5 min / 5) [demand smoothing]
  ratio   = supply / demand

  if ratio < 0.4:  surge_multiplier = 2.0
  if ratio < 0.6:  surge_multiplier = 1.5
  if ratio < 0.8:  surge_multiplier = 1.2
  else:            surge_multiplier = 1.0
```

Surge multipliers are shown to the rider before booking with explicit confirmation. This is both a user experience requirement and a regulatory requirement in several markets.

## Why this is an Insane-level design

At SDE-2: use Redis GEORADIUS, done.
At SDE-3: explain WHY it works (space-filling curve, O(log n) range query on sorted set), explain the distributed lock for driver state, design the surge computation pipeline, and handle the hotspot problem (New Year's Eve: 10 000 drivers within 500m of a venue — GEORADIUS must still return in < 50 ms despite high density in one cell).

The hotspot fix for GEORADIUS: shard drivers by H3 cell. Each H3 cell at resolution 7 has ≤ ~200 drivers even at extreme density. Keep per-cell sorted sets (`drivers:cell:{h3_index}`) instead of one global sorted set. At query time, expand to adjacent cells until you have enough candidates.

## Verify

```bash
bash courses/course-14-system-design/challenges/09-design-uber-dispatch/verify.sh
```

All five sections + geospatial index scheme named + consistency discussion → flag printed.
