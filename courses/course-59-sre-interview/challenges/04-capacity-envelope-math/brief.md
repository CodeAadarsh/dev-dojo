# Challenge 04 — Capacity Envelope Math

## Scenario

Design storage for a user event analytics system:

- **100 million users**
- **50 events per user per day** (page views, clicks, API calls)
- **Retain events for 90 days**
- **Event record size:** 200 bytes per event (structured JSON, typical for analytics)
- **Compression ratio:** 2:1 (conservative estimate — mixed text and binary fields)
- **Replication factor:** 3 (standard distributed storage for durability)

## Your Task

Create a file at:
```
~/.kube-dojo-work/sre-interview/04-capacity-envelope-math/capacity_plan.md
```

The file must contain your capacity calculation, showing each step, and must include the final total storage required in TB.

## Required Sections

Your `capacity_plan.md` must include all of these sections (exact headers required):

```
## Daily Event Volume
## Raw Storage (90 days)
## Compressed Storage
## Replicated Storage
## Total With Headroom
```

## The Target Value

The final answer (Total With Headroom) must be **135 TB**.

Hint: the math flows as:
1. Daily events = 100M × 50 = 5 billion events
2. Raw per day = 5B × 200 bytes = 1 TB/day
3. Raw 90 days = 1 TB × 90 = 90 TB
4. Compressed (2:1) = 90 / 2 = 45 TB
5. Replicated (3×) = 45 × 3 = 135 TB

The "Total With Headroom" section should state **135 TB** as the final number.

## Verification

Run `verify.sh` to check your capacity_plan.md.

## Show Your Work

The document should show the calculation at each step. An SRE interview expects you to walk the interviewer through the math, not just recite the answer.
