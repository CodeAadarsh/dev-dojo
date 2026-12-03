# Module 7 — Behavioral FAANG SRE

## Why This Module Matters

Behavioral rounds at Grafana Labs, Uber, and Atlassian are structured interviews, not casual conversations. Each question probes a specific SRE leadership competency. Without structured preparation, 80% of candidates underdeliver here — even strong engineers who have done the work.

---

## The STAR Method for SRE

**S — Situation:** 1–2 sentences. Context without backstory.
**T — Task:** What was your specific responsibility?
**A — Action:** What did *you* specifically do? Use "I", not "we".
**R — Result:** Quantified outcome. Numbers, not adjectives.

For SRE behavioral answers, the action section should include:
- Technical decision and why (tradeoffs considered)
- Team coordination or communication
- How you handled uncertainty or incomplete information

The result should include at least one metric: MTTR, error rate improvement, toil hours saved, latency reduction.

---

## Canonical SRE Behavioral Scenarios

### "Tell me about a major incident you led."

**Structure your answer:**
1. Set severity and scope (users affected, services down)
2. Your role in the incident (IC, responder, SME)
3. One key decision you made and why
4. How you communicated during the incident
5. MTTR and what you would do differently

**Example answer:**

"At SAP, our log ingestion pipeline — processing 100 GB/day — experienced a full-stop failure during a midnight deployment. 60% of our monitoring visibility went dark for our customers. I was the on-call responder and declared a Sev-1 within 3 minutes of the first alert.

I took IC role because the original IC was unavailable. I assembled the pipeline team and assigned an SME to each subsystem: Kafka, Fluentd, and the Prometheus exporter. I had the scribe start the timeline doc immediately.

The key decision: within 15 minutes we had two hypotheses — a Kafka partition rebalance triggered by the deploy, or a Fluentd config error. I made the call to roll back the deploy while continuing to investigate in parallel. Some engineers pushed back — they wanted 10 more minutes to confirm the hypothesis first. I overrode because we had only 20% error budget remaining for the month and rolling back was low-risk.

Rollback took 7 minutes. Pipeline recovered in full at T+28 minutes. MTTR: 28 minutes. The root cause was a Fluentd config change that introduced a 10-second timeout instead of 10 minutes — we confirmed this post-mitigation and fixed the config in the next deploy 48 hours later.

What I'd do differently: I should have required the Fluentd config diff to be part of the deploy review. That gap became an action item — we now require a structured diff review for all Fluentd changes."

---

### "Tell me about a time you reduced toil."

**Structure:** Identify the toil, quantify it, describe the automation, quantify the savings.

**Example answer:**

"Our Kubernetes cluster had 300+ pods that required manual label rotation every time we updated the environment tag for a deployment. This happened 15–20 times per month during blue-green releases. Each rotation took 20 minutes of manual kubectl commands, with human error risk (wrong namespace, missing pod).

I quantified it: 15 rotations/month × 20 min = 5 engineer-hours/month of pure toil. I automated it with a Bash script that reads the target label from a ConfigMap, iterates over all pods in the target namespace, and applies the label with error handling and dry-run mode. I added it to the CI pipeline as a post-deploy step.

Result: label rotations now take 30 seconds with zero manual intervention. 5 engineer-hours/month recovered. Zero label errors since deployment. The script is now used by two other teams."

---

### "Describe a time you disagreed with your team and how you handled it."

**Key principle:** Disagree and commit. Voice the disagreement technically, make the case once, then commit to the team's decision if overruled.

**Example answer:**

"My team wanted to set our SLO at 99.99% to match our competitor's marketing claim. I disagreed — our database was single-AZ PostgreSQL, which realistically supports 99.9% at best. I ran the math: 99.99% requires <52 minutes of downtime per year. A single unplanned DB failover takes 60–90 seconds, plus we had 2 planned maintenance windows of 30 minutes each per month. We were mathematically certain to breach 99.99%.

I brought the analysis to the team meeting: failure mode inventory, actual maintenance schedule, historical downtime from the last 12 months. The data was clear. The engineering manager initially resisted because of the marketing optics. I proposed setting the SLO at 99.9%, which we could actually meet, and separately improving the architecture to earn 99.99% over 6 months.

The team accepted the 99.9% SLO and added a 6-month database HA project to the roadmap. The key was: I brought data, not opinion. And I explicitly said I'd commit to the final decision — I wasn't trying to block the work, I was trying to avoid a future SLA breach."

---

## Questions to Ask the Interviewer

Questions at the end of an SRE interview signal depth of thinking. Each question should demonstrate you've considered operational realities, not just the job description.

**High-signal questions:**

For Grafana Labs:
- "How does the Grafana Cloud team balance the SLO requirements across Loki, Mimir, and Tempo when they share infrastructure? What happens when Loki's error budget constrains a Mimir deploy?"
- "How mature is your chaos engineering practice? Do you have game days, and are they targeted at specific failure modes or broad randomized experiments?"

For Uber:
- "How does the on-call rotation handle M3DB and the real-time data platform separately from the core ride service? Is there an SRE team per product line?"
- "How do you handle the transition from reactive on-call to proactive reliability work when the incident volume is high?"

For Atlassian:
- "With Jira being multi-tenant at scale, how do you isolate SLO tracking across tenants? Do you have per-tenant SLOs or aggregate SLOs?"
- "How has moving to the Jira Cloud platform changed the on-call model from the Data Center days?"

For Razorpay/PhonePe:
- "How do you maintain RBI compliance SLOs during high-traffic events like Diwali? Is there a separate ops mode for those periods?"

**What to avoid:**
- "What's the work-life balance like?" (too early, signals wrong priorities)
- "What does a typical day look like?" (vague, low signal)
- "What tech stack do you use?" (should know this from the JD)

---

## Compensation Negotiation for SRE-2

**Research first:**
- Levels.fyi for India and international data
- Target: Grafana Labs SRE-2 India band ~40–55 LPA, international 100–140K USD total comp
- Atlassian India SRE: 35–50 LPA + RSUs
- Uber India SRE-2: 40–60 LPA + stock
- Microsoft India SRE-2: 35–50 LPA + ESPP

**Negotiation principles:**
1. Never give the first number. If asked for expected CTC, say "I'm flexible on base — I'd rather understand the full comp structure including equity and bonus."
2. After offer: "I'm very excited about this role. I've done some research and believe the market for this level and skill set is around [15-20% above offer]. Is there flexibility?"
3. Negotiate everything: base, joining bonus, equity cliff, vacation, remote allowance.
4. Have a competing offer (real or pending) — it's the most effective lever.
5. Never lie about an offer. Never fabricate a competing offer.

**For SDE targeting SRE-2:**
Your leverage: production experience with K8s, observability (LGTM stack), on-call incident command. These are rare in India at 2 YOE. The "SRE is rare" argument is legitimate and should be used.

---

## Common Behavioral Questions Bank

| Question | Competency Being Tested |
|----------|------------------------|
| "Tell me about a major incident you led" | IC skills, communication, decision under pressure |
| "Describe how you reduced toil" | Automation mindset, ROI quantification |
| "Tell me about a time you disagreed with your team" | Technical courage, data-driven persuasion |
| "Describe a time you improved observability" | SLI/SLO thinking, monitoring design |
| "Tell me about a system you made more reliable" | Reliability architecture, tradeoffs |
| "Describe your on-call experience" | On-call sustainability, escalation judgment |
| "Tell me about a postmortem you wrote" | Blameless culture, action item quality |
| "How do you balance feature work and reliability work?" | Prioritization, error budget policy |
| "Tell me about a time you failed" | Self-awareness, learning from mistakes |
| "Why SRE instead of SWE?" | Career intentionality, genuine interest in reliability |

## Debugging Interview Preparation

Behavioral interview failures are almost always structural — either the answer lacks quantified results, attributes team work to "we" instead of "I", or the STAR format breaks down in the action section.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Answer ends without a metric | Result section uses adjectives ("much better", "significantly improved") | For every story, identify one number: MTTR in minutes, error rate drop in %, toil hours saved per month |
| Interviewer asks "what did you specifically do?" | Action section said "we" throughout — the interviewer can't tell what your contribution was | Rewrite the A section using "I"; reserve "we" for team context, not personal action |
| Answer runs over 5 minutes | Situation and task sections are too long; backstory eating into action and result | STAR is 1–2 sentences per section for S and T; 3–5 sentences for A; 2 sentences for R |
| "Tell me about a time you failed" draws a blank | No prepared failure story with a learning outcome | Prepare one story where you made a wrong call, explain what data you lacked, and state what you'd do differently |
| Interview questions run out before the end of the slot | Interviewer's questions exhausted; no questions asked to the interviewer | Prepare 3 high-signal questions per target company (see Module 8); asking good questions demonstrates operational depth |
| Compensation negotiation ends at first offer | First offer accepted without counter — left money on the table | Practice the counter script: "I'm excited about this role; I've benchmarked the market and believe X is fair — is there flexibility?" |
| Disagreement story comes across as combative | The story focuses on proving the other side wrong rather than on the data-driven process | Reframe: "I brought data, not opinion, and said I'd commit to the team's decision" — the outcome is a team win |

### Diagnose each

```bash
# Review and rehearse: time yourself on 3 key behavioral stories
# Target: S+T in <30 seconds, A in <90 seconds, R in <30 seconds total

# Verify your metrics are real: check production logs/dashboards before the interview
kubectl get --raw /apis/metrics.k8s.io/v1beta1/nodes | \
  jq '.items[] | {name: .metadata.name, cpu: .usage.cpu}'

# Confirm on-call page counts for quantifying toil reduction
kubectl get events --all-namespaces \
  --field-selector reason=BackOff \
  --sort-by=.lastTimestamp | wc -l
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the four STAR components and their ideal length for an SRE behavioral answer — which section must contain at least one quantified metric?
2. Walk through the canonical "major incident you led" story structure — name the five elements that must appear in the answer.
3. Walk through the canonical "reduced toil" story structure — what four things must you quantify to make the answer convincing?
4. Explain the "disagree and commit" principle — what does a strong behavioral answer about disagreement demonstrate to the interviewer?
5. Name five of the ten behavioral questions from the question bank and state which SRE competency each one tests.
6. Write a high-signal question you would ask a Grafana Labs interviewer that demonstrates you understand their multi-product reliability challenge.
7. Explain the compensation negotiation principle "never give the first number" — what should you say instead when asked for expected CTC?
8. Describe what makes a question to the interviewer "low signal" — give two examples of questions to avoid and explain why.
9. State the SRE-2 compensation benchmarks for your top two target companies in India — what sources would you use to verify these numbers?

➡ Next: Module 8 — Company-Specific Deep Dive
