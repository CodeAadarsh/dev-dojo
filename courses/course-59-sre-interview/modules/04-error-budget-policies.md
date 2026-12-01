# Module 4 — Error Budget Policies

## Why This Module Matters

Multi-window burn-rate alerting is the most technically precise SRE topic in Grafana Labs and Uber interviews. Expect a whiteboard question asking you to design a burn rate alert. This module gives you the math and the judgment.

---

## From SLO to Burn Rate

**Setup:**
- SLO: 99.9% availability over 30 days
- Error budget: 0.1% of total requests
- In requests: if 1M req/day, budget is 1,000 bad requests/day × 30 = 30,000 bad requests in 30 days
- In time: 30 × 24 × 60 × 0.001 = 43.2 minutes of downtime budget

**Burn rate formula:**
```
burn_rate = error_rate / (1 - SLO)
          = error_rate / 0.001   [for 99.9% SLO]
```

If 1% of requests are failing: burn_rate = 0.01 / 0.001 = 10

A burn rate of 10 means you're exhausting the 30-day budget in 3 days.

**Time to budget exhaustion at a given burn rate:**
```
exhaustion_hours = (30 * 24) / burn_rate
                 = 720 / burn_rate
```

| Burn Rate | Budget Exhaustion |
|-----------|-------------------|
| 1         | 720 hours (30 days — steady state) |
| 2         | 360 hours (15 days) |
| 6         | 120 hours (5 days) |
| 14.4      | 50 hours (~2 days) |
| 36        | 20 hours |
| 72        | 10 hours |
| 1440      | 30 minutes |

---

## Multi-Window Multi-Burn-Rate Alerts

Simple threshold alerts on error rate have problems:
- **Too sensitive (short window):** Triggers on brief traffic spikes, creates alert fatigue
- **Too slow (long window):** Major outages are detected late

The Google SRE Workbook solution: multi-window, multi-burn-rate alerting. Fire on two conditions:
1. Fast burn (high burn rate, short window): catches severe outages quickly
2. Slow burn (moderate burn rate, long window): catches gradual drift before it consumes the budget

**Standard configuration for 99.9% SLO:**

| Window | Burn Rate | Alert Severity | Meaning |
|--------|-----------|----------------|---------|
| 1h     | 14.4      | Page (Sev-1)   | At this rate, 30-day budget exhausted in 50 hours |
| 6h     | 6         | Page (Sev-2)   | At this rate, 30-day budget exhausted in 5 days |
| 3d     | 1         | Ticket         | Drifting at exactly SLO — will exhaust by month end |

The multi-window trick: an alert fires only if *both* a short window AND a long window exceed the threshold. This prevents false positives from brief spikes while still catching sustained degradations.

**PrometheusRule for 1h/6h multi-window:**
```yaml
groups:
- name: slo_burn_rate
  rules:
  # Fast: fires if both 1h and 5m windows burn fast
  - alert: HighErrorBudgetBurn
    expr: |
      (
        job:request_error_rate:ratio_rate1h{job="payments-api"} > (14.4 * 0.001)
        and
        job:request_error_rate:ratio_rate5m{job="payments-api"} > (14.4 * 0.001)
      )
    for: 1m
    labels:
      severity: critical
    annotations:
      summary: "High error budget burn — 30-day budget exhausted in <50h"

  # Slow: fires if both 6h and 30m windows burn at moderate rate
  - alert: MediumErrorBudgetBurn
    expr: |
      (
        job:request_error_rate:ratio_rate6h{job="payments-api"} > (6 * 0.001)
        and
        job:request_error_rate:ratio_rate30m{job="payments-api"} > (6 * 0.001)
      )
    for: 1m
    labels:
      severity: warning
    annotations:
      summary: "Medium error budget burn — 30-day budget exhausted in <5d"
```

**Why the double-window?**

If only the 1h window is checked, a 15-minute traffic spike causes a false page. If only the 5m window is checked, a 2-minute blip causes a page. With both: a blip passes the 5m threshold but fails the 1h threshold — no page. A real outage passes both — page.

---

## Recording Rules

Burn rate alerting requires recording rules to avoid expensive range queries inside alert expressions.

```yaml
groups:
- name: slo_recording_rules
  interval: 30s
  rules:
  # Total requests per window
  - record: job:request_total:rate1h
    expr: sum(rate(http_requests_total{job="payments-api"}[1h]))
  - record: job:request_total:rate5m
    expr: sum(rate(http_requests_total{job="payments-api"}[5m]))
  - record: job:request_total:rate6h
    expr: sum(rate(http_requests_total{job="payments-api"}[6h]))
  - record: job:request_total:rate30m
    expr: sum(rate(http_requests_total{job="payments-api"}[30m]))

  # Error rate ratio per window
  - record: job:request_error_rate:ratio_rate1h
    expr: |
      sum(rate(http_requests_total{job="payments-api",status=~"5.."}[1h]))
      /
      sum(rate(http_requests_total{job="payments-api"}[1h]))
  - record: job:request_error_rate:ratio_rate5m
    expr: |
      sum(rate(http_requests_total{job="payments-api",status=~"5.."}[5m]))
      /
      sum(rate(http_requests_total{job="payments-api"}[5m]))
  - record: job:request_error_rate:ratio_rate6h
    expr: |
      sum(rate(http_requests_total{job="payments-api",status=~"5.."}[6h]))
      /
      sum(rate(http_requests_total{job="payments-api"}[6h]))
  - record: job:request_error_rate:ratio_rate30m
    expr: |
      sum(rate(http_requests_total{job="payments-api",status=~"5.."}[30m]))
      /
      sum(rate(http_requests_total{job="payments-api"}[30m]))
```

---

## Error Budget Policy Documents

The policy document defines the organizational response to budget states. It should be linked from every SLO definition.

**Structure:**
```
Service: payments-api
SLO: 99.9% request success rate, 30-day rolling window
Error Budget: 0.1% = 43.2 minutes/month

Policy:

Budget Remaining > 50%:
  - Normal feature velocity
  - On-call rotation standard cadence
  - Reliability work: 20% of sprint capacity

Budget Remaining 25–50%:
  - All PRs require two reviewers (including SRE reviewer)
  - Performance impact section required in all PRs touching the hot path
  - Reliability work: 40% of sprint capacity
  - Weekly error budget review in team sync

Budget Remaining 10–25%:
  - Feature freeze: only P0 bugs and reliability fixes merge
  - Deploy window reduced: no deploys Friday–Sunday
  - Reliability work: 70% of sprint capacity
  - Engineering manager notified

Budget Remaining < 10%:
  - Full freeze: no deploys except emergency fixes approved by SRE lead
  - Incident review required before any deploy
  - Reliability work: 100% until budget restored to >25%
  - Director-level notification

Budget Exhausted:
  - Emergency response mode
  - On-call extended to 24/7 coverage
  - SLA breach protocols initiated
  - Escalation to VP Engineering
```

---

## Freeze vs Accelerate Decisions

The error budget policy encodes the freeze/accelerate decision. The key insight: freeze isn't punishment, it's math.

**Accelerate (budget > 50%):**
Engineering has demonstrated the system is reliable. The budget is a signal to take measured risks — experiment, deploy, iterate fast. The team has earned this.

**Normal velocity (25–50%):**
Proceed but with more scrutiny. Each deploy consumes budget. Code reviews should include "does this add error surface area?"

**Slow down (10–25%):**
The system is signaling it needs attention. The right response is to redirect engineering capacity toward reliability before features.

**Freeze (<10%):**
Statistical inevitability: at <10% remaining, a single Sev-2 incident will likely exhaust the budget. The expected value of shipping a feature (revenue) must exceed the expected cost of a likely SLA breach (contractual penalties + customer churn). It almost never does.

The freeze decision should not require a meeting. It should be automatic, defined in the policy, executed without debate. That's why you write the policy *before* the incident, not during it.

---

## Common Interview Questions — Module 4

**Q: Explain multi-window burn rate alerting.**
A: A burn rate measures how quickly you're consuming your error budget relative to the allowed rate. A burn rate of 1 is steady state — you'll use exactly your budget by window end. Multi-window alerting fires only when both a short window (5m or 1h) and a long window (1h or 6h) exceed a burn rate threshold. The short window catches the current moment, the long window confirms it's sustained. This reduces false positives from brief traffic spikes while ensuring real outages page quickly.

**Q: At what burn rate should you page on-call vs. create a ticket?**
A: I use two tiers. Burn rate >14.4 on a 1h window (budget exhausted in <50 hours) → page immediately. Burn rate >6 on a 6h window (budget exhausted in <5 days) → page with lower urgency. Burn rate >1 on a 3-day window → create a ticket. These numbers come from the Google SRE Workbook multi-window alerting recommendations.

**Q: What's your error budget policy when the budget is at 5%?**
A: Full freeze. No feature deploys. The expected cost of a Sev-1 incident at 5% remaining (which would exhaust the budget and breach the SLA) far exceeds the revenue from any feature. All engineering capacity redirects to reliability. No deploy proceeds without IC approval. We track the budget daily and don't resume deploys until we're above 15%, ideally 25%.
