# Solution — Capacity Envelope Math

## capacity_plan.md

```markdown
# Storage Capacity Plan — User Event Analytics System

**Date:** 2026-11-30
**Author:** SRE Team
**Scenario:** 100M users, 50 events/day, 90-day retention, 200 bytes/event

---

## Daily Event Volume

users = 100,000,000
events_per_user_per_day = 50
daily_events = 100,000,000 × 50 = 5,000,000,000 events/day (5 billion)

## Raw Storage (90 days)

bytes_per_event = 200
raw_per_day = 5,000,000,000 × 200 bytes = 1,000,000,000,000 bytes = 1 TB/day
raw_90_days = 1 TB × 90 days = 90 TB

## Compressed Storage

compression_ratio = 2:1 (conservative for mixed JSON/binary fields)
compressed = 90 TB / 2 = 45 TB

## Replicated Storage

replication_factor = 3
replicated = 45 TB × 3 = 135 TB

## Total With Headroom

No additional headroom multiplier applied — the 2:1 compression estimate
is already conservative (actual compression may reach 4:1 for structured logs).

**Total required storage: 135 TB**
```

## The Math (single formula)

```
storage_TB = users × events_per_day × bytes_per_event × retention_days
             / compression_ratio × replication_factor
             / (1024^4)

           = 100e6 × 50 × 200 × 90 / 2 × 3 / 1e12
           = 5e9 × 200 × 90 / 2 × 3 / 1e12
           = 90,000 × 10^9 bytes / 2 × 3 / 10^12
           = 90 TB / 2 × 3
           = 135 TB
```

## Write the File

```bash
mkdir -p ~/.kube-dojo-work/sre-interview/04-capacity-envelope-math
# Write the capacity_plan.md content above to the file
bash verify.sh
```
