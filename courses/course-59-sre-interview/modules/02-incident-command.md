# Module 2 — Incident Command Mastery

## Why This Module Matters

Incident management is the highest-stakes SRE skill. Interviewers ask "walk me through a major incident you led" expecting you to demonstrate structured command, calm communication, and clear decision-making under pressure — not heroics.

---

## Incident Roles

Modern incident command uses defined roles so responders don't collide. At Grafana Labs and Atlassian these roles are explicit in runbooks. At Uber they're embedded in uIRC (Uber Incident Response Center).

**Incident Commander (IC)**
- Single decision-maker. The IC owns the incident from declaration to resolution.
- Does NOT debug or write code during the incident. Delegates all technical work.
- Responsibilities: declare severity, assemble response team, track the timeline, make the call to escalate or stand down, run the postmortem kickoff.
- Mental model: air traffic controller, not pilot.

**Communications Lead (Comms)**
- Owns all external and internal communication.
- Posts status page updates, sends Slack summaries every 15–30 minutes, communicates with customer success, support, executives.
- Keeps the IC's attention on technical mitigation, not updates.
- Key rule: never post speculation. Post facts + impact + ETA if known.

**Scribe / Chronicler**
- Maintains the live incident document with a timestamped timeline.
- Records: who joined, what was tried, what was observed, what changed.
- Output becomes the foundation of the postmortem timeline.
- Do not filter — record everything even if it turns out to be irrelevant.

**Subject Matter Experts (SMEs)**
- Called in by the IC on demand. Not standing members of the incident.
- One SME per subsystem: storage, networking, database, application.
- Report findings to the IC, don't self-direct.

**On-call Responder**
- The initial responder who declares the incident and may serve as first IC.
- Responsible for initial triage and escalation decision.

For small incidents (Sev-3), IC and responder may be the same person. For Sev-1, all roles are always filled.

---

## Severity Classification

Severity levels vary by company. Here is a battle-tested 4-tier model that maps to Grafana Labs and Atlassian conventions:

| Level | Name     | Criteria                                                        | Response Time | Comms Cadence |
|-------|----------|-----------------------------------------------------------------|---------------|---------------|
| Sev-1 | Critical | Customer data at risk, complete service outage, SLA breach likely | 5 min        | 10 min        |
| Sev-2 | Major    | Significant feature outage, >10% user impact, SLO burning fast  | 15 min        | 30 min        |
| Sev-3 | Minor    | Partial degradation, <5% user impact, workaround exists         | 1 hour        | 2 hours       |
| Sev-4 | Low      | Cosmetic, single-user, no SLO impact                           | Next business day | Ticket only |

Severity is set by the IC based on impact, not by what broke. A critical service responding with 100% 5xx is Sev-1. A batch job failing is Sev-3.

Always bias toward higher severity at declaration — downgrade when you have more information, never upgrade late.

---

## Incident Timeline

A well-structured incident follows this lifecycle:

```
Detection → Triage → Declaration → Response → Mitigation → Resolution → Review
```

**Detection:** Automated alert fires (preferred) or user report (slow). The gap between event start and detection is MTTD (Mean Time to Detect). Minimize with good alerting.

**Triage:** First responder assesses: is this real? What's the blast radius? Should this be an incident? Takes < 5 minutes for Sev-1.

**Declaration:** IC declares the incident, assigns a severity, opens the incident bridge (war room / Slack incident channel), starts the timeline doc. Clock starts here for SLA tracking.

**Response:** IC assembles SMEs. Scribe starts logging. Comms sends first status update. Parallel investigation branches begin.

**Mitigation:** The service is restored to acceptable behavior. This may be via rollback, traffic shift, or a temporary workaround. MTTR is measured to this point. The root cause may not yet be known.

**Resolution:** Root cause identified, permanent fix deployed or tracked, incident declared over. Status page updated.

**Review:** Postmortem scheduled within 48 hours. Timeline verified by scribe. Action items drafted.

---

## Blameless Postmortems

The purpose of a blameless postmortem is to extract system-level learnings that prevent recurrence — not to find someone to blame.

**Why blameless?**

Blame creates incentives to hide mistakes. If a postmortem assigns blame, engineers will hide the next incident longer. If the postmortem asks "how did the system allow this to happen?", engineers are incentivized to surface problems early and completely.

The key insight from Sidney Dekker: humans are not the cause of system failures. They are the trigger that reveals a latent weakness the system already contained.

**Postmortem structure:**

1. **Title and Severity:** Be specific. "Database Failover Caused 47-Minute Checkout Outage on 2026-11-15" not "DB Incident."
2. **Impact:** Quantified. "Approximately 23,000 checkout requests failed over 47 minutes (12% of hourly traffic). Estimated €18,000 GMV impact."
3. **Timeline:** Exact timestamps, in UTC. Source from logs, not memory.
4. **Detection:** How was it found? Alert, user report, monitoring dashboard?
5. **Root Cause:** One sentence. The underlying system condition, not the human action.
6. **Contributing Factors:** 3–7 factors that made the incident worse or harder to detect/mitigate.
7. **What Went Well:** 2–4 things. This normalizes the format and identifies strengths to preserve.
8. **Action Items:** SMART. Owner, due date, priority.

---

## 5-Whys vs Fishbone Diagrams

**5-Whys:**
Iterative root cause technique. Ask "why" five times. Best for simple, linear causal chains.

Example:
- Why did users experience errors? The database returned connection refused.
- Why did the database return connection refused? Connection pool was exhausted.
- Why was the connection pool exhausted? A slow query held connections for >30 seconds.
- Why was the query slow? A missing index on the payments table after a schema migration.
- Why was the index missing? The migration script was reviewed but not tested against production data volume.

Root cause: migration testing does not include index validation on production-scale data.

**Fishbone (Ishikawa) Diagram:**
Best for complex incidents with multiple contributing factors from different domains. Categories: People, Process, Technology, Environment.

For a Sev-1 involving a failed deployment that caused data loss:
- **People:** no second reviewer on deploy, on-call didn't have context on the new service
- **Process:** no staging environment with production-scale data, no rollback runbook for this service
- **Technology:** feature flag system didn't cover this code path, no circuit breaker on the data write path
- **Environment:** incident happened during traffic peak when errors had maximum impact

Use 5-Whys when the chain is linear. Use Fishbone when the incident had multiple contributing arms.

---

## Common Interview Questions — Module 2

**Q: Walk me through how you'd run a Sev-1 incident.**
A: Declare the incident, set severity, open the bridge. Assign scribe to start the timeline. Assign comms to draft the first status update. I take IC. I gather one SME per suspected domain — don't bring everyone, bring the right people. Within 10 minutes I want: blast radius confirmed, initial hypothesis, one mitigation path being pursued. I check in every 10–15 minutes: what do we know, what are we trying, what's the ETA. I make the call to escalate if we're not converging in 30 minutes. I stand down when user impact is resolved, not when root cause is found.

**Q: What makes a postmortem blameless?**
A: The questions asked. If the postmortem asks "who deployed this?", it's blame. If it asks "what made this deploy possible to reach production without detection?", it's blameless. The writing reflects this: "the system allowed" not "the engineer did." Action items fix systems and processes, not people.

**Q: How do you prevent an incident from recurring?**
A: Action items in the postmortem must be SMART: specific, measurable, assigned, realistic, time-bound. Each item has a named owner and a due date. We track them in Jira/Linear with weekly review. If an action item isn't closed in two weeks, it escalates to the engineering manager. We also do a 30-day review: did the fix hold? Did the same failure mode recur in a different part of the system?

## Debugging Incident Response

Incident response failures are almost always process failures: unclear roles, slow detection, or poor communication — not technical inability.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Incident detected by user report instead of monitoring | Alert thresholds too conservative, or the failure mode was not covered by any alert | Add a multi-window burn rate alert; treat each user-reported incident as evidence of a monitoring gap |
| Multiple engineers making uncoordinated changes during Sev-1 | No IC declared; engineers self-directing in parallel | Explicitly declare an IC within the first 5 minutes; IC must announce "I am IC, all actions go through me" |
| Root cause not found within 60 minutes | SMEs working in silos without sharing findings to the IC | IC must run a 10-minute check-in cycle: "what do we know, what are we trying, what's the ETA" |
| Incident declared closed but users still affected | Mitigation (impact stopped) confused with resolution (root cause fixed) | Track two separate timestamps: mitigation time and resolution time; never close until user impact is fully gone |
| Postmortem not completed within 48 hours | No postmortem owner assigned during incident close | Before standing down, the IC names a postmortem owner and schedules the review meeting |
| Severity under-declared at start | First responder anchored on initial low-impact view; impact grew without upgrading severity | Bias toward higher severity at declaration; downgrade when you have data, never upgrade late |
| On-call responder can't find the runbook | Runbook URL not in the alert annotation, or runbook is outdated | Add `runbook_url` annotation to every alert rule; test runbooks quarterly |

### Diagnose each

```bash
# Check MTTR trends from alert history (Alertmanager)
curl -s 'http://alertmanager:9093/api/v2/alerts?silenced=false&inhibited=false' | \
  jq '.[] | {alert: .labels.alertname, duration: .endsAt}'

# Measure detection gap: check alert firing time vs log event time
kubectl logs -n production <pod> --since=2h | \
  grep -E "ERROR|FATAL" | head -20

# Verify runbook URLs are set in alert rules
kubectl get prometheusrule -A -o json | \
  jq '.items[].spec.groups[].rules[] | select(.alert) | {name: .alert, runbook: .annotations.runbook_url}'
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name the five incident roles and describe the single most important responsibility of each in one sentence.
2. Explain the IC's mental model — what is the IC NOT doing during a Sev-1, and why?
3. Describe the 7-stage incident lifecycle from Detection to Review and what happens at each stage.
4. State the four severity levels, their criteria, response time requirements, and comms cadence.
5. Explain why you should bias toward higher severity at declaration, not lower.
6. Describe the difference between "mitigation" and "resolution" in an incident — why does the distinction matter for MTTR tracking?
7. Explain the key difference between a blameless postmortem and a blame-assigning one — what is the question the blameless version asks?
8. Compare 5-Whys and Fishbone diagrams — when would you use each one?

➡ Next: Module 3 — Postmortem Craft
