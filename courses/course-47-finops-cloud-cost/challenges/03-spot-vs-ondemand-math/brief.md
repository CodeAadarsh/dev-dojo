# Spot vs On-Demand Math

A startup runs `image-resize` — a stateless image-processing service that runs jobs off an SQS queue. Jobs are individually idempotent: if a pod is interrupted, the job returns to the queue and another pod picks it up. P99 job duration is 90 seconds.

Your manager asks: "Should we move this to spot?" You pull up the pricing and do the math.

## Work directory

```
~/.kube-dojo-work/course-47/03-spot-vs-ondemand-math/
├── scenario.json    ← workload and pricing parameters
├── answers.py       ← YOUR answers to fill in
└── checker.py       ← validates your answers and prints the flag on success
```

## The scenario

`scenario.json` contains:

```json
{
  "workload": {
    "name": "image-resize",
    "type": "stateless-queue-consumer",
    "instances": 20,
    "hours_per_month": 730,
    "spot_eligible": true,
    "interruption_handling": "job-returns-to-queue",
    "p99_job_duration_seconds": 90
  },
  "pricing": {
    "instance_type": "m5.xlarge",
    "on_demand_per_hr": 0.192,
    "spot_per_hr": 0.057,
    "region": "us-east-1",
    "note": "Pricing is illustrative; AWS spot prices fluctuate. Use these exact figures for the calculation."
  },
  "interruption_model": {
    "weekly_interruption_rate": 0.03,
    "interruption_cost_minutes": 2,
    "note": "3% of spot instances are interrupted per week. Each interruption costs 2 minutes of lost work (1 job in-progress). Jobs are re-queued automatically."
  }
}
```

## Mission

Open `answers.py` and compute the three values:

```python
# 1. Monthly cost on-demand: 20 instances × on_demand_rate × 730 hours
on_demand_monthly_cost = 0.0

# 2. Monthly cost on spot: 20 instances × spot_rate × 730 hours
spot_monthly_cost = 0.0

# 3. Spot savings percentage vs on-demand
#    savings_pct = (on_demand - spot) / on_demand * 100
#    Round to 1 decimal place. Ignore interruption overhead (it's negligible at 3%/week).
spot_savings_pct = 0.0

# 4. Is spot appropriate for this workload? True or False
spot_is_appropriate = None
```

## Formulas

```
on_demand_monthly = instances × od_rate × hours_per_month
spot_monthly      = instances × spot_rate × hours_per_month
savings_pct       = (on_demand_monthly - spot_monthly) / on_demand_monthly × 100
```

## Interruption impact (for context, not for the math)

At 3%/week interruption rate:
```
interruptions_per_week = 20 instances × 0.03 = 0.6 interruptions/week
lost_work_per_week     = 0.6 × 2 minutes = 1.2 minutes/week
lost_work_per_month    = 1.2 × 4 = 4.8 minutes/month
uptime_hours_per_month = 20 × 730 = 14,600 instance-hours
lost_pct               = 4.8 / (14600 × 60) = 0.0005%
```

The interruption overhead is negligible for this queue-based workload. The job is idempotent and returns to the queue — spot is unambiguously the right choice here.

## When spot IS appropriate

| Workload characteristic | Spot-eligible? |
|------------------------|---------------|
| Stateless, idempotent jobs | Yes |
| Queue consumers (SQS, Kafka) with offset commit | Yes |
| Batch data processing (Spark, Flink) with checkpointing | Yes |
| Stateful services without graceful drain | No |
| Databases, cache nodes | No |
| Services with P99 latency SLAs < 2 minutes | Risky |
| Jobs with P99 duration > 15 minutes (high restart cost) | Risky |

## Verify

```bash
bash courses/course-47-finops-cloud-cost/challenges/03-spot-vs-ondemand-math/verify.sh
```

The checker validates all four answers within tolerance. The flag is printed only when all pass.
