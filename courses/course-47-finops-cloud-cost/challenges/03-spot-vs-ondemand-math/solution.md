# Solution: Spot vs On-Demand Math

## The completed answers.py

```python
on_demand_monthly_cost = 20 * 0.192 * 730   # = 2803.20
spot_monthly_cost      = 20 * 0.057 * 730   # = 832.20
spot_savings_pct       = round((2803.20 - 832.20) / 2803.20 * 100, 1)  # = 70.3
spot_is_appropriate    = True
```

## Derivation

```
on_demand_monthly = 20 instances × $0.192/hr × 730 hr/month = $2,803.20
spot_monthly      = 20 instances × $0.057/hr × 730 hr/month = $832.20
savings           = $2,803.20 - $832.20 = $1,971.00
savings_pct       = $1,971 / $2,803.20 × 100 = 70.3%
```

## Why spot is appropriate here

Three conditions must all hold:

1. **Stateless / no durable local state**: image-resize pods read from S3, process, write to S3. No local disk state that would be lost on interruption.
2. **Idempotent with automatic retry**: SQS visibility timeout returns the job to the queue if the consumer dies. No data loss.
3. **Job duration < interruption warning window**: P99 job duration is 90 seconds. AWS gives 2-minute (120-second) SIGTERM notice before reclaiming a spot instance. The in-progress job has time to complete or checkmate cleanly.

If ANY of these conditions failed — e.g., jobs took 20 minutes (would be interrupted mid-run), or state was local (lost on kill), or no retry mechanism existed — spot would be inappropriate or would require major re-architecture.

## The break-even threshold

Spot makes economic sense whenever the discount exceeds the interruption cost:

```
break_even: spot_rate / od_rate < 1 - interruption_cost_fraction

interruption_cost_fraction = interruptions_per_hour × restart_time_hours
                           = (0.03/week × 20 instances) / (7×24 hours) × (2/60 hours)
                           = 0.6/168 × 0.0333
                           = 0.000119

spot_rate / od_rate = 0.057 / 0.192 = 0.297

0.297 < 1 - 0.000119 = 0.999881 ✓ ← spot is profitable by a large margin
```

The break-even condition is essentially: spot must cost less than on-demand. For a 70% discount, interruption overhead would have to exceed 70% of instance-hours for spot to be a bad deal. That never happens in practice for queue-based workloads.

## Production pattern: mixing spot and on-demand

In production, running 100% spot on a critical service is risky during mass reclamation events (a spot price spike in the AZ). The standard pattern:

```
20% on-demand baseline (always running, absorbs initial traffic)
80% spot (scales cost by 0.2×od + 0.8×spot = 0.2×0.192 + 0.8×0.057 = $0.0838/hr effective rate)

vs 100% on-demand: $0.192/hr
effective savings: (0.192 - 0.0838) / 0.192 = 56.4% savings
vs 100% spot:      70.3% savings

The 20/80 split sacrifices 13.9 percentage points of savings for resilience.
```

For `image-resize` (queue-based, can handle interruption), 100% spot is defensible. For a web API, 20/80 is the safer default.
