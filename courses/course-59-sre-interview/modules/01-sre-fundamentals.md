# Module 1 — SRE Fundamentals Review

## Why This Module Matters

Interviewers at Grafana Labs and Uber open with definitional questions not to catch you on vocabulary but to calibrate whether you think operationally. Every answer should connect a definition to a production consequence.

---

## SLIs, SLOs, SLAs

**Service Level Indicator (SLI):** A quantitative measure of a specific aspect of service behavior. The only valid SLIs are ratios of good events to total events (or latency as a histogram quantile, saturation as a percentage).

Good SLIs:
- `success_rate = good_requests / total_requests`
- `latency_p99 = 99th percentile of request duration`
- `availability = uptime_seconds / (uptime_seconds + downtime_seconds)`

Bad SLIs (never use in an interview):
- "CPU under 80%" — this is a cause, not a user-visible outcome
- "disk latency < 1ms" — again, infrastructure proxy, not user experience

**Service Level Objective (SLO):** A target value for an SLI over a rolling window. Example: `99.9% of requests succeed over a 28-day rolling window`.

The SLO is an internal engineering commitment. It is *not* a customer promise. The SLO should be tighter than the SLA to leave buffer.

**Service Level Agreement (SLA):** A contractual obligation to customers with financial consequences for breach. SLAs are set by product and legal, not engineering. If engineering's SLO is 99.9%, the SLA might be 99.5%.

Interview framing: "We set the SLO at 99.9% and the SLA at 99.5%. The 0.4-point gap gives us operating room — we can breach the SLO without immediately breaching the SLA, giving us time to mitigate before customers are financially affected."

---

## Error Budgets

An error budget is `1 - SLO`. If your SLO is 99.9% over 28 days:

```
budget_minutes = 28 * 24 * 60 * (1 - 0.999)
               = 40,320 * 0.001
               = 40.32 minutes of allowed downtime
```

Error budget is a *shared resource* between reliability and velocity:
- If budget is healthy (>50% remaining): deploy faster, take more risks
- If budget is at 25%: slow down, fix reliability first
- If budget is exhausted: freeze feature releases, focus entirely on reliability work

This is the key SRE insight: the error budget converts the reliability vs. velocity tradeoff into a *data-driven* decision rather than a political fight.

**Burn rate** = how fast you are consuming the error budget relative to the allowed rate.

A burn rate of 1 means you're consuming budget at exactly the SLO rate — you'll use all the budget by window end.
A burn rate of 14.4 means you'll exhaust the 30-day budget in 50 hours.

```
burn_rate = (1 - actual_availability) / (1 - SLO)
```

---

## Toil Quantification

**Toil** = manual, repetitive, automatable operational work that scales linearly with service growth and produces no lasting value.

Google's rule: keep toil below 50% of an SRE team's time. Above that, you're not building reliability, you're just running faster on the treadmill.

Quantifying toil for an interview answer:
1. Count incidents that required manual intervention last quarter
2. Estimate average minutes per incident
3. Total toil minutes = incidents × avg_minutes
4. Compare to total on-call hours

Example answer: "We had 120 on-call pages last quarter. 80 of them were disk-full alerts on the logging cluster that required manual log rotation. Each took 15 minutes. That's 20 hours of toil per quarter. I automated the rotation — it now runs as a CronJob and that 20 hours is eliminated."

Toil is not:
- Novel engineering problems (even hard ones)
- Code reviews, design docs, postmortems
- On-call that required judgment, not just execution

---

## The Four Golden Signals

From the SRE Book, Chapter 6. For any service, instrument these four:

**1. Latency**
Time to serve a request. Distinguish success latency from error latency — a request that fails in 1ms is not "fast", it's broken.
Key metric: p50, p95, p99, p999. Use histograms, not averages.

**2. Traffic**
Demand on the system. For HTTP: requests/second. For storage: writes/second. For queues: messages/second. This is the numerator in many capacity calculations.

**3. Errors**
Rate of requests that fail. Distinguish explicit failures (5xx) from implicit failures (200 with wrong content, timeouts before SLO threshold). An SLO-breaching slow response that returns 200 is still an error from the user's perspective.

**4. Saturation**
How "full" the service is. The measure of a resource constraint. CPU saturation = % of time CPU is fully busy. Memory saturation = % of memory used. Queue saturation = queue depth / max queue depth.
Saturation predicts problems before they hit latency/errors — a service at 80% CPU has little headroom before latency degrades.

Interview tip: when asked "how would you monitor X", answer with one metric per golden signal and explain which one you'd page on vs. which you'd track as a trend.

---

## Production Readiness Reviews (PRR)

A PRR is a gate before a new service or major feature goes to production. The SRE team runs it. The goal is to verify the service meets the bar required for the SRE team to take ownership of it.

Standard PRR checklist:
- SLOs defined and baselined
- Dashboards exist for all four golden signals
- Alerts fire before the SLO is breached (not after)
- Runbooks exist for all alert categories
- Load test completed at 2× expected peak
- Graceful degradation behavior documented
- Rollback procedure tested (not just written)
- Dependencies identified with their SLOs
- Data retention and deletion policy defined
- On-call training for the initial responder team

A service that ships without a PRR will create toil for the SRE team. The PRR is the moment where SRE says "yes, we accept this operational risk" or "you need to fix X before we take this on."

---

## Common Interview Questions — Module 1

**Q: What's the difference between an SLO and an SLA?**
A: SLO is an internal engineering target — the promise the engineering team makes to itself. SLA is the external contractual commitment with financial consequences. SLO is typically stricter so we have a buffer.

**Q: How do you decide what SLO to set for a new service?**
A: Start from user expectations, not infrastructure capacity. Survey: what latency makes users abandon a request? What error rate do users notice? Set the SLO at a threshold that reflects that — then verify the system can actually meet it. Never set a 99.99% SLO for a service backed by a single-AZ database.

**Q: Describe your team's error budget policy.**
A: "We used a tiered policy. Under 50% remaining: standard velocity. 25–50%: all PRs require two reviewers and performance impact assessment. Under 25%: feature freeze, only reliability work and fixes merge. Under 10%: incident review before any deploy."

**Q: How do you quantify toil?**
A: Track on-call interrupts. Flag any that are: manual, repetitive, could be automated, don't require engineering judgment. Sum the time. Report as a percentage of total on-call hours in the weekly SRE sync. If it exceeds 30%, start the automation sprint.

## Debugging SLI/SLO Implementations

A correctly designed SLO tracks user experience; most SLO failures stem from measuring infrastructure proxies instead of user-visible outcomes.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| SLO appears healthy but users are filing tickets about failures | SLI measures 5xx only, missing slow responses that return 200 | Add latency SLI alongside success rate; count requests that exceeded the latency budget as "bad events" |
| Error budget is consumed faster than expected | SLO window is too short (e.g., 7 days), making normal variation look like budget burn | Switch to a 28- or 30-day rolling window; shorter windows amplify noise |
| Alert fires constantly even during normal operation | Burn rate threshold too low for the measurement window (e.g., short-window alert with burn rate = 1) | Use multi-window alerting: a short window for fast burn and a long window for sustained burn |
| Team ignores error budget policy during feature freeze | Policy was never committed to by engineering management, or the policy document is out of date | Get explicit sign-off from engineering manager on the policy before an incident forces the freeze discussion |
| SLI is an infrastructure metric (CPU, disk I/O) | SLO was set by infra team using infra metrics rather than user-facing event metrics | Redefine the SLI as a ratio of good events (successful requests within latency budget) to total events |
| Budget exhausted but no one noticed until SLA breach | No multi-window burn rate alerting; only daily digest reviews | Implement burn rate alerting in Prometheus/Grafana; alert at burn_rate > 14.4 on 1h window |
| Toil exceeds 50% of on-call time | Manual intervention required for incidents that should be automated | Audit on-call pages for the last quarter; identify top 3 repetitive categories and write automation for each |

### Diagnose each

```bash
# Calculate current burn rate from Prometheus (28-day SLO = 99.9%)
# error_rate = ratio of bad requests over the measurement window
# burn_rate = error_rate / 0.001

# Query for 1-hour error rate ratio (requires recording rule)
# job:request_error_rate:ratio_rate1h{job="my-service"}

# Count on-call pages by category to identify toil candidates
kubectl get events --field-selector reason=BackOff \
  --all-namespaces --sort-by=.lastTimestamp | head -50

# Review alertmanager firing history
curl -s http://alertmanager:9093/api/v2/alerts | \
  jq '.[] | {alertname: .labels.alertname, startTime: .startsAt}'
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Define SLI, SLO, and SLA in one sentence each — then explain the relationship between them and why the SLO is set tighter than the SLA.
2. Give two examples of valid SLIs and two examples of invalid SLIs, explaining why the invalid ones fail.
3. Calculate the error budget in minutes for a 99.9% SLO over a 28-day window.
4. Explain what a burn rate of 14.4 means — how long until budget exhaustion, and what alert action should it trigger?
5. Define "toil" in the SRE sense. Give an example of work that is toil and work that is not, and explain why the distinction matters.
6. Name the four golden signals. For each one, state what it measures and whether you would page on it or treat it as a trend metric.
7. Describe the Production Readiness Review checklist at a high level — name five items on it and explain why each one is a gate.
8. Explain how the error budget converts the reliability-vs-velocity tradeoff into a data-driven decision.

➡ Next: Module 2 — Incident Command Mastery
