# Module 3 — Postmortem Craft

## Why This Module Matters

Writing a compelling postmortem is a craft skill that interviewers will probe directly — often by handing you a fake incident log and asking you to produce one. The ability to reconstruct a timeline, calculate impact accurately, and write SMART action items separates senior SRE candidates from junior ones.

---

## Timeline Reconstruction

The postmortem timeline is the backbone of the document. It must be exact, in UTC, and sourced from logs — not from memory.

**Sources (in priority order):**
1. Infrastructure logs (the ground truth — timestamps don't lie)
2. Monitoring system events (Grafana/Prometheus alert history)
3. Deployment pipeline events (CI/CD system timestamps)
4. Slack incident channel (human actions, decisions)
5. Status page update history

**Common reconstruction mistakes:**
- Using relative times ("10 minutes after the deploy") — convert everything to wall clock UTC
- Missing the event horizon: the incident started before the alert fired
- Conflating mitigation time (impact stopped) with resolution time (fix deployed)
- Forgetting "what went well" moments — alert fired in 2 minutes is worth documenting

**Timeline format:**

```
2026-11-15 03:14:00 UTC  — Deploy v2.3.1 of payments-service pushed to production (100% rollout)
2026-11-15 03:17:12 UTC  — Prometheus alert "PaymentSuccessRateLow" fires (threshold: <99.5%)
2026-11-15 03:17:40 UTC  — On-call (Alice) acknowledges, begins triage
2026-11-15 03:19:03 UTC  — Alice declares Sev-2, opens #incident-payments-20261115
2026-11-15 03:21:00 UTC  — Bob joins as IC; Alice transitions to SME
2026-11-15 03:23:15 UTC  — Error pattern identified: DB connection timeouts in payments-service logs
2026-11-15 03:28:00 UTC  — Hypothesis: schema migration in v2.3.1 added index without CONCURRENTLY
2026-11-15 03:31:00 UTC  — Confirmed: index build locked the payments table for 14 minutes
2026-11-15 03:35:00 UTC  — Rollback to v2.3.0 initiated
2026-11-15 03:38:30 UTC  — Success rate recovers to 99.7% — impact mitigated
2026-11-15 03:38:30 UTC  — MTTR: 21 minutes 18 seconds from first alert
2026-11-15 03:45:00 UTC  — Root cause confirmed, postmortem scheduled
2026-11-15 04:00:00 UTC  — Status page resolved, incident closed
```

---

## Impact Calculation: % User-Hours Affected

Impact must be quantified for the postmortem to be actionable. Two key metrics:

**Users affected:**
```
users_affected = impacted_requests / avg_requests_per_user_per_incident_window
```

Or, if you have session data:
```
users_affected = unique_user_ids with ≥1 failed request during the window
```

**% User-hours affected:**
```
user_hours_affected = users_affected × (incident_duration_hours)
total_user_hours = DAU × incident_duration_hours
pct_user_hours = (user_hours_affected / total_user_hours) × 100
```

Example calculation:
- DAU: 500,000 users
- Incident duration: 21 minutes = 0.35 hours
- Users affected (peak traffic, all requests failing): 60,000
- Total user-hours in window: 500,000 × 0.35 = 175,000
- Affected user-hours: 60,000 × 0.35 = 21,000
- % user-hours affected: 21,000 / 175,000 = 12%

For financial services (Razorpay, PhonePe), also calculate GMV impact:
```
failed_transactions = failed_requests × avg_transaction_value
```

---

## Contributing Factors vs Root Cause

The root cause is *one* — the underlying system condition that, if fixed, would have prevented the incident. Contributing factors made it worse, harder to detect, or harder to resolve.

**Root cause must be a system/process gap, never a person's action:**

Wrong: "Engineer deployed without testing"
Right: "Migration scripts are not executed against a production-scale dataset in staging before deployment"

Wrong: "Alert threshold was too low"
Right: "Alert threshold configuration is not reviewed during PRR"

**Contributing factors (examples):**
- The index build took 14 minutes because the payments table has 2.1B rows, but the migration test environment has only 1M rows
- The on-call responder was not familiar with the payments schema migration process — no runbook existed
- The error budget was already at 15% when this incident began, limiting our tolerance
- The monitoring dashboard didn't show DB lock events directly — required log grep to diagnose

---

## Writing SMART Action Items

Every action item from a postmortem must be SMART. Vague action items die in backlog.

**S — Specific:** What exactly will be done?
Bad: "Improve testing"
Good: "Add a production-scale dataset (100M rows) to the staging payments DB for migration testing"

**M — Measurable:** How will we know it's done?
Bad: "Better monitoring"
Good: "Add a Grafana alert for `pg_locks_count > 10` on the payments schema, with a 2-minute firing window"

**A — Assigned:** Who is the named owner?
Bad: "Team to fix"
Good: "Owner: Priya (backend SRE), reviewed by: Bob (IC)"

**R — Realistic:** Is this achievable in the given timeframe?
If the root cause requires a 6-month refactor, that's a separate project. The postmortem action item is to mitigate the risk in the meantime.

**T — Time-bound:** When is it due?
Bad: "ASAP"
Good: "Due: 2026-12-15 (4 weeks)"

**Priority tiers:**
- P0: Must complete before next deploy of the affected service
- P1: Complete within 2 weeks
- P2: Complete within the quarter
- P3: Backlog, revisit at next quarterly review

---

## Postmortem Anti-Patterns

**The name-and-shame postmortem:** Any document that leads with who was involved is broken. The first reviewer will note it, and word will spread that postmortems are unsafe. Response rates drop, incidents get hidden.

**The essay postmortem:** 10 pages of narrative with no structured sections, no quantified impact, no SMART action items. Nobody reads it, nobody follows up.

**The 20-action-item postmortem:** If everything is a priority, nothing is. Cap action items at 5–7. The rest go to a "considered but deferred" section.

**The unsourced timeline:** "Around 3am" is not a postmortem timeline. If you don't have exact log timestamps, that's itself an action item: "Add structured logging with UTC timestamps to payments-service."

**The postmortem that never ships:** Drafted, reviewed once, then forgotten. Needs an owner and a close-by date (typically 5 business days after the incident).

---

## Postmortem Template (Interview-Ready)

```markdown
# [Service] [Brief Description] — [Date]

**Severity:** Sev-N  
**Duration:** X minutes (HH:MM UTC — HH:MM UTC)  
**Author:** [name]  
**Status:** Draft / In Review / Closed  

## Impact
[Quantified: N users, X% traffic, $Y GMV, Z% user-hours]

## Timeline
[Timestamped, UTC, sourced from logs]

## Root Cause
[One sentence. System/process gap, not human action.]

## Contributing Factors
- [Factor 1]
- [Factor 2]

## What Went Well
- [Strength 1]
- [Strength 2]

## Action Items
| Item | Owner | Due | Priority |
|------|-------|-----|----------|
| [Specific action] | [Name] | [Date] | P0–P3 |

## Lessons Learned
[2–3 sentences. What does the broader org learn from this?]
```

---

## Common Interview Questions — Module 3

**Q: Walk me through a postmortem you wrote.**
A: Use the template above as your mental outline. Lead with impact (quantified), give 4–5 timeline points (not all 20), name the root cause in one sentence, name 2 contributing factors, and name 1–2 action items you personally owned. End with whether the action items shipped and whether the fix held.

**Q: How do you calculate the customer impact of an incident?**
A: I quantify it in three dimensions: users affected (unique users with at least one failed request), duration (time from first impact to mitigation), and economic impact (failed transactions × average transaction value). For the postmortem I express it as "% user-hours affected" because it normalizes across incidents of different durations.

**Q: What's the most important part of a postmortem?**
A: The action items. The timeline reconstructs the past; the action items determine whether we're safer in the future. If the action items aren't SMART and tracked, the postmortem is just archaeology.

## Debugging Postmortem Quality

A failing postmortem is one that doesn't prevent recurrence — the signs are vague timelines, unquantified impact, and action items that die in backlog.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Postmortem timeline uses relative times ("around 3am") | Timeline was reconstructed from memory, not log timestamps | Re-derive every timestamp from infrastructure logs, monitoring events, and CI/CD pipeline records |
| "Root cause" section blames a person | Author conflated human action (trigger) with system condition (root cause) | Rewrite as a system/process gap: "the system allowed X" not "engineer did X" |
| Impact section says "many users affected" | No session data or request logs were queried during the incident | Calculate: unique user IDs with ≥1 failed request, or estimate via DAU × (peak_failed_rate × duration) |
| Action items not completed after 4 weeks | No named owner, no due date, or items are too large to complete atomically | Apply SMART criteria: specific, measurable, assigned (named person), realistic, time-bound (exact date) |
| Postmortem has 20+ action items | No prioritization; all items treated as equal | Cap at 5–7 items; move the rest to "considered but deferred" with a quarterly review date |
| Postmortem never reviewed by the team | No review meeting scheduled; document sits in a draft state | Schedule the review within 48 hours of incident close; assign the postmortem owner at IC stand-down |
| Same incident type recurs 3 months later | Action items shipped but root cause not fully addressed | Add a 30-day and 90-day review checkpoint; check whether the fix held and whether the same failure mode appeared elsewhere |

### Diagnose each

```bash
# Reconstruct event timeline from pod logs (last 3 hours)
kubectl logs -n production <service> --since=3h --timestamps | \
  grep -E "ERROR|FATAL|timeout" | sort -k1

# Check which action items from last postmortem are still open
# (from Linear: filter by label=postmortem and status!=done)
curl -s "https://linear.app/api/issues?label=postmortem&status=open" | \
  jq '.issues[] | {title: .title, assignee: .assignee.name, dueDate: .dueDate}'

# Count failed requests during incident window using Prometheus
# increase(http_requests_total{status=~"5.."}[21m] @ <incident-end-epoch>)
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name the five sources for postmortem timeline reconstruction in priority order and explain why infrastructure logs come first.
2. Write the formula for "% user-hours affected" and explain what each variable represents.
3. Explain the difference between root cause and contributing factors — give one example of each for a database-related incident.
4. Apply the SMART framework to a vague action item like "improve testing" — rewrite it as a SMART action item.
5. Name and describe the five postmortem anti-patterns and what each one signals about postmortem culture.
6. Describe the two timestamps that mark MTTR — what does "mitigation" mean as opposed to "resolution"?
7. Explain what makes a postmortem "blameless" at the sentence level — give a blameless and a blame-assigning version of the same statement.
8. Describe the postmortem template structure — name all eight sections in order and state the purpose of each.

➡ Next: Module 4 — Error Budget Policies
