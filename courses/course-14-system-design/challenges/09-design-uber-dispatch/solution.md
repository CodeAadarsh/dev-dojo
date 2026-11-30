# Solution — Design a Real-Time Ride Dispatch System

The flag is `KUBE{s2_cells_make_geo_fast}`.

---

## Capacity (derived)

```
Location write throughput:
  50 000 drivers × (1 update / 4 sec) = 12 500 writes/sec
  At 64 bytes/record: 12 500 × 64 = 800 000 bytes/sec = 781 KB/s

Ride request throughput:
  5 000 requests/minute = 83.3 requests/sec

Concurrent trips (steady state):
  Average trip duration = 15 minutes
  New trips/sec = 83.3
  Concurrent = 83.3 × (15 × 60) = 75 000 concurrent trips
  
Surge recalculation:
  500 H3 cells × (1 recalc / 60 sec) = 8.3 recalculations/sec  (trivial)

Storage for active driver locations (Redis):
  50 000 drivers × (location record ~200 bytes in Redis hash) = 10 MB  (trivial)
```

---

## API

```
POST   /v1/drivers/location
  Body:  { driver_id, lat, lng, heading, speed, timestamp }
  → 204

POST   /v1/rides/request
  Body:  { rider_id, pickup_lat, pickup_lng, destination_lat, destination_lng }
  → 201 { ride_id, status: "MATCHING", surge_multiplier, eta_seconds }

POST   /v1/rides/{ride_id}/offers/{offer_id}/accept
  → 200 { ride_id, driver_id, driver_eta_seconds }

POST   /v1/rides/{ride_id}/offers/{offer_id}/decline
  → 200 { status: "FINDING_NEXT_DRIVER" }

WebSocket  /v1/drivers/{driver_id}/offers
  Server-push: { offer_id, ride_id, pickup_lat, pickup_lng, timeout_seconds: 15 }
```

---

## Geospatial Index

### Why B-tree fails

A B-tree index on `(lat, lng)` supports bounding-box queries:
```sql
SELECT * FROM drivers
WHERE lat BETWEEN 12.95 AND 12.99
  AND lng BETWEEN 77.57 AND 77.61
  AND status = 'AVAILABLE'
```

This returns all drivers in a 4.4 km × 4.4 km bounding box around (12.97, 77.59). Two problems:
1. The box includes corners that are √2 × farther than the center. The query fetches ~40% false positives (corners outside the actual radius circle).
2. At 50 000 drivers, even a bounding-box scan on a btree is O(k) where k can be thousands. Sorting by distance requires a full scan of the result set.

### S2 cell index (Google)

S2 projects the Earth's surface onto a cube, then subdivides each cube face recursively into cells using a Hilbert space-filling curve. Each cell at level L has ~4× more cells at level L+1.

| Level | Avg cell size | Use case |
|-------|---------------|----------|
| 7 | 300 km × 300 km | Country-level |
| 13 | ~1.3 km × 1.3 km | Neighborhood |
| 15 | ~325 m × 325 m | City block |
| 20 | ~10 m × 10 m | Specific location |

For dispatch: index drivers at level 13 (~1.3 km cells). A rider lookup fetches the cell and all 8 adjacent cells (covering a ~4 km radius), then ranks by exact distance.

### H3 hexagonal grid (Uber's production choice)

H3 uses hexagonal cells at 15 resolution levels. Resolution 7 cells are ~1.3 km wide.

**Why hexagons over squares?** A square has 4 edge-neighbors at distance d and 4 corner-neighbors at distance d√2. A hexagon has 6 neighbors all at the same distance d. This matters for surge: a surge multiplier at the border between two H3 cells is shared equally with all 6 neighbors, not asymmetrically as with squares.

### Redis GEORADIUS implementation

Redis stores geospatial data as a sorted set where the score is a 52-bit geohash of (lat, lng):
```redis
GEOADD drivers:available 77.59 12.97 "driver_123"
GEOADD drivers:available 77.61 12.98 "driver_456"

GEORADIUS drivers:available 77.59 12.97 2 km ASC COUNT 10 WITHCOORD WITHDIST
  → ["driver_123", dist=0.1km, lat=12.97, lng=77.59]
     ["driver_456", dist=2.3km, ...]
```

This is O(N + log M) where N is drivers within radius and M is total drivers in sorted set. At 50 000 drivers and 2 km radius, N is typically 100–500 — very fast.

**Hotspot sharding:** At New Year's Eve (10 000 drivers in a 500m area), the global sorted set query returns 10 000 candidates before filtering. Solution: shard by H3 cell at resolution 9 (~170m cells). Keep per-cell sorted sets: `drivers:cell:{h3_cell_id}`. At query time, expand from center cell to adjacent cells until you have enough candidates.

---

## Dispatch Loop

```
1. Rider requests pickup at (lat, lng)
   → compute H3 cell for pickup location
   → GEORADIUS to find top 20 available drivers within 3 km, sorted by distance
   → score each driver: (distance_weight × dist) + (eta_weight × eta) + (rating_weight × rating)
   → ranked list = [d1, d2, d3, ..., d20]

2. Offer to d1:
   → SET dispatch:lock:driver_{d1.id} {ride_id} NX EX 30   -- atomic Redis lock
   → if nil: d1 was locked by another dispatch, skip to d2
   → if OK:  send WebSocket offer to driver app: { ride_id, pickup, timeout: 15s }
   → start 15-second accept timer

3. Driver accepts:
   → DELETE dispatch:lock:driver_{d1.id}
   → UPDATE ride SET status=MATCHED, driver_id=d1.id
   → UPDATE driver SET status=EN_ROUTE
   → push notification to rider: "Driver en route, ETA Xs"

4. Driver declines or timer expires:
   → DELETE dispatch:lock:driver_{d1.id}
   → remove d1 from candidate list; offer to d2
   → up to 3 retries; if all decline: notify rider "no drivers nearby, retrying..."

5. Rider cancels (before match):
   → DELETE ride record; release any locks
```

**Driver state machine:**
```
OFFLINE ──(app open)──→ AVAILABLE
AVAILABLE ──(offer sent)──→ OFFERED
OFFERED ──(accept)──→ EN_ROUTE
OFFERED ──(decline/timeout)──→ AVAILABLE
EN_ROUTE ──(arrived)──→ ARRIVED
ARRIVED ──(trip starts)──→ IN_TRIP
IN_TRIP ──(trip completes)──→ AVAILABLE
any state ──(app close / heartbeat timeout)──→ OFFLINE
```

Heartbeat: driver app sends a ping every 30 seconds. If no ping in 90 seconds, driver transitions to OFFLINE and is removed from the available pool.

---

## Surge Pricing

```
Every 60 seconds (per city, run by Surge Service):
  for each H3 cell at resolution 7:
    supply  = COUNT of AVAILABLE drivers whose current_h3_cell = this_cell
    demand  = (pending_rides in this_cell) + 0.3 × (completed_rides_in_last_5min / 5)
    
    if demand == 0:
      multiplier = 1.0
    else:
      ratio = supply / demand
      if   ratio < 0.40: multiplier = 2.0
      elif ratio < 0.60: multiplier = 1.5
      elif ratio < 0.80: multiplier = 1.2
      else:              multiplier = 1.0

  Store in Redis: HSET surge:cells {h3_cell_id} {multiplier}  (TTL 120s)
```

**Rider experience:** Before confirming booking, the app shows "Prices are 1.5× higher than normal due to high demand. Confirm?" The rider must tap through a confirmation screen. This is a regulatory requirement in India (Consumer Protection Act guidelines on dynamic pricing disclosure).

**Driver behavior response:** Surge multipliers cause drivers to navigate toward high-surge cells (visible in driver app as heatmap). This self-corrects supply over 5–10 minutes. The 60-second recalculation cadence is fast enough to react to events (stadium dispersal) but not so fast that drivers get whipsawed by moment-to-moment noise.

---

## Driver State Consistency

### The double-offer problem

Dispatch Service is stateless and horizontally scaled to N replicas. Two replicas both respond to ride requests simultaneously. Both call GEORADIUS and both get driver_123 as the nearest available driver. Without coordination, both send an offer to driver_123.

**Wrong fix:** a database row lock (`SELECT ... FOR UPDATE`). This works but requires a synchronous DB round trip on every dispatch, adding 10–50 ms to match latency.

**Correct fix:** Redis distributed lock with NX (set-if-not-exists):
```
Dispatch A: SET dispatch:lock:driver_123 ride_456 NX EX 30 → "OK"   (wins)
Dispatch B: SET dispatch:lock:driver_123 ride_789 NX EX 30 → (nil)  (loses; picks driver_124)
```

The NX option is atomic in Redis — there is no TOCTOU race. Only one caller gets "OK".

**TTL rationale:** 30 seconds = 15s offer window + 15s safety margin. If the dispatch node crashes after acquiring the lock (before the driver responds), the lock auto-expires and the driver becomes available again after 30 seconds. This creates a 30-second unavailability window for one driver — acceptable.

**Consistency model:** This is **optimistic locking** at the application layer. The system is eventually consistent: a driver's status in Redis is authoritative; the PostgreSQL `drivers` table is updated asynchronously for analytics. The dispatch hot path never touches PostgreSQL.

---

## Failure modes

| Scenario | Effect | Fix |
|----------|--------|-----|
| Dispatch node crashes holding Redis lock | Driver unavailable for 30s | Lock TTL auto-expires |
| Redis primary fails | Location index unavailable; dispatch stops | Redis Sentinel/Cluster; failover < 30s |
| GPS spoofing (driver claims wrong location) | Dispatched to wrong pickup | Server-side consistency check: reject updates > 200 km/h speed delta |
| Hotspot density (10K drivers in 1 cell) | GEORADIUS too slow on global sorted set | Shard by H3 cell; per-cell sorted sets |
| Rider cancels after driver en route | Driver wasted trip; refund SLA | Cancellation fee after N minutes; partial compensation to driver |

---

## What a staff engineer pushes back on

1. **"Can't we just use PostGIS with a GiST index?"** — Yes, for a moderate-scale service (< 5 000 concurrent drivers). PostGIS GIST index on GEOMETRY columns supports fast radius queries. At 50 000 drivers with 12 500 writes/sec, PostgreSQL becomes the write bottleneck. Redis sorted sets (geohash scores) handle 100 000 writes/sec with sub-millisecond latency.

2. **"We'll keep all driver locations in memory on each dispatch node — no Redis needed."** — At 50 000 drivers × 64 bytes = 3.2 MB per node. That's manageable. But with 10 dispatch nodes, you'd need a gossip protocol to replicate location updates to all nodes within 4 seconds (the update interval). The fan-out is 12 500 writes/sec × 10 nodes = 125 000 internal messages/sec. Redis cluster is simpler and battle-tested.

3. **"The driver's GPS is accurate to 3 meters — we don't need H3 cells for surge."** — Surge is a macro-level signal (neighborhood supply/demand balance), not a micro-level one. Computing surge at the individual driver level (3-meter granularity) is meaningless — you need an aggregate over a ~1 km² area. H3 resolution 7 (~1.3 km hexagons) is the right granularity.
