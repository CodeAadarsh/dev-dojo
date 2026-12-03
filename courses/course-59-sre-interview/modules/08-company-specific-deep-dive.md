# Module 8 — Company-Specific Deep Dive

## Why This Module Matters

Interviewers at target companies want to see that you understand their specific reliability challenges — not generic SRE theory. This module provides the operational context that separates a prepared candidate from a generic one.

---

## Grafana Labs

### What They Run

Grafana Cloud is a managed observability platform serving hundreds of thousands of organizations. The core stack:

**Loki** — horizontally scalable log aggregation. Architecture: Distributor (write path) → Ingester (in-memory/WAL) → Compactor → Object Storage (S3/GCS). Querier reads from both ingesters (hot) and object storage (cold).

**Mimir** — horizontally scalable Prometheus-compatible metrics. Write path: Distributor → Ingester → Compactor → Object storage. Ruler evaluates recording/alerting rules. Alertmanager handles deduplication and routing.

**Tempo** — distributed tracing. Same write path pattern. TraceQL for trace queries.

**The Grafana Cloud SRE challenge:** These three systems are operationally independent but share infrastructure (object storage, networking, ingester nodes in some deployments). An SRE at Grafana Labs must understand all three deeply.

### Key Operational Concerns

**Loki ingestor memory:** Loki ingesters hold uncompressed log chunks in memory. Under high cardinality (many unique label combinations), memory usage spikes rapidly. The SRE intervention: enforce max streams per tenant, set ingester chunk target size to manage flushing frequency.

**Mimir cortex ring consistency:** Mimir uses a consistent hash ring for shard assignment. If an ingester is slow to leave the ring (e.g., due to a stuck shutdown), data written to it may not be queryable. The SRE intervention: monitor `cortex_ring_members` and alert on ring member mismatch; automate ingester pod drain before node maintenance.

**Tempo TraceQL memory spikes:** Complex TraceQL queries (structural matchers, attribute conditions) can OOM a querier. The SRE intervention: resource limits + query timeout enforcement + circuit breaker on query complexity score.

### On-Call at Grafana Labs

Grafana Labs is a remote-first company across timezones. On-call uses a "follow-the-sun" model: US, Europe, and APAC rotations. Each rotation handles their timezone's business hours.

For India-based SREs: APAC rotation. Expect pages during India daytime (which covers APAC business hours) for Grafana Cloud issues in that region.

Escalation: On-call SRE → SRE lead → system owners. First escalation happens after 15 minutes without progress on a Sev-1.

---

## Uber

### What They Run

Uber operates at extreme scale: millions of trips per day across hundreds of countries, real-time matching at <1 second latency.

**M3DB** — Uber's internal time series database. Built to replace InfluxDB at scale. Key design: shared-nothing architecture, column-oriented storage, aggressive compression. M3DB is what powers Uber's real-time metrics at billions of data points per minute.

**uSPF (Uber Service Platform Foundation)** — Uber's internal RPC framework. Built on gRPC + Thrift. Every service-to-service call goes through uSPF, which handles load balancing, circuit breaking, retries, and observability. SRE at Uber means deep knowledge of uSPF behavior.

**DOSA (DOcument Store Architecture)** — Uber's consistent, distributed document store. Used for trip data, driver profiles, real-time dispatch state.

**Cadence** — Uber's open-source workflow orchestration engine. Used for long-running business processes (trip lifecycle, payment reconciliation).

### Key Operational Concerns

**Real-time reliability of the matching service:** Matching (connecting driver to rider) must complete in <1 second. If matching latency degrades, users abandon. The SRE challenge: M3DB query latency, uSPF circuit breaker thresholds, and geographic shard assignments all affect matching latency simultaneously.

**Surge pricing and reliability:** Traffic spikes during events, weather, and surge periods. The SRE intervention: pre-scaling playbooks triggered by surge_multiplier > 2, load shedding on non-critical services (recommendations, promotions) to protect the matching and dispatch path.

**Multi-region data consistency:** Uber uses a "region-first" model: each trip is owned by one region. Cross-region requests are minimized. The SRE challenge: when a region goes down (e.g., AWS us-east-1), trips in-flight must be migrated to another region without losing state.

### On-Call at Uber

Uber has service-specific SRE teams. The Core Platform SRE team owns the matching, dispatch, and pricing services. Each team runs a weekly on-call rotation with explicit escalation paths.

Uber invented the concept of "reliability dashboards" per service: a single URL per service that shows SLO status, burn rate, top errors, and open incidents. This is now a best practice across the industry.

---

## Atlassian

### What They Run

Atlassian Cloud is a multi-tenant SaaS platform serving millions of organizations on Jira, Confluence, Trello, and Bitbucket. The key challenge: multi-tenancy at scale with strict data isolation.

**Edge** — Atlassian's internal CDN and routing layer. Routes requests to the correct tenant's data plane.

**Piper** — Atlassian's internal deployment platform. Handles progressive rollouts across the multi-tenant fleet.

**Bitbucket Pipelines** — CI/CD product that must handle bursty workloads (everyone's CI runs on Monday morning after the weekend).

### Key Operational Concerns

**Multi-tenancy and noisy neighbors:** A single large customer (e.g., a Fortune 500 with 50K Jira users) generating heavy API traffic can degrade other tenants. The SRE intervention: per-tenant rate limiting, resource quotas enforced at the Edge layer, automatic noisy-neighbor detection and throttling.

**Rolling deploys across millions of tenants:** A deploy that changes schema or behavior must be rolled out progressively. Atlassian uses "feature cohorts" — rollout to 1% of tenants, monitor error rates per cohort for 24 hours, expand if healthy. An SRE's job is monitoring the rollout health dashboard and making the promote/rollback call.

**Jira Service Management SLO compliance:** JSM customers pay for specific response time SLOs. Atlassian tracks these per-tenant and must alert internally before a customer's SLO is breached — not after.

### On-Call at Atlassian

Atlassian operates "follow-the-sun" on-call with hubs in Sydney, Amsterdam, and New York. India-based SREs would typically join the APAC rotation from the Sydney hub timezone (IST+4:30).

Atlassian pioneered "incident analysis" (their term for postmortems) with public incident reports on status.atlassian.com. Reading these is excellent interview preparation — they model exactly the format and depth expected.

---

## Razorpay / PhonePe

### The Payment Gateway Reliability Challenge

Payment systems face a reliability constraint unlike most software: regulatory compliance. The Reserve Bank of India (RBI) mandates:

**RBI compliance requirements:**
- Transaction data must be stored within India (data localization)
- Uptime reports must be submitted quarterly to RBI
- Incident reports for payment failures affecting >10,000 transactions must be filed within 2 hours
- Audit logs must be retained for 10 years
- Real-time transaction monitoring for fraud detection

**Practical SLO design for payments:**
The industry SLO for a payment gateway is not a simple availability percentage. It is multi-dimensional:
- **Initiation SLO:** 99.9% of payment initiation requests succeed within 2 seconds
- **Settlement SLO:** 99.99% of initiated payments reach a terminal state (success/failure) within 3 minutes
- **Reconciliation SLO:** 100% of transactions are reconciled daily by 06:00 IST

The settlement SLO is usually more expensive to meet than initiation because it requires bank API reliability — which is not in Razorpay's control. The SRE intervention: retry queues, dead-letter queues for failed settlements, automatic escalation to bank partners when settlement failure rate exceeds 0.1%.

### Festival Traffic (Diwali, Big Billion Day)

Indian payment gateways see 5–10× normal traffic during major events. SRE preparation:

1. **Load test at 10× peak:** 4 weeks before the event date
2. **Identify and fix the 3 biggest bottlenecks** found in load test
3. **Pre-scale infrastructure:** Double normal capacity 24 hours before
4. **War room activation:** SRE team on standby, 24/7 during the event window
5. **Degradation playbook:** Which features to disable if approaching capacity (e.g., statement PDF generation, email notifications) while protecting the transaction path
6. **Post-event review:** Was the traffic forecast accurate? What degraded? Action items for next event.

### PhonePe-Specific Architecture

PhonePe uses a microservices architecture with ~300 services. Key reliability concepts:

**UPI reliability:** UPI transactions go through NPCI. Latency and availability depend on NPCI infrastructure, which PhonePe does not control. SRE intervention: NPCI health dashboard, automatic user communication when NPCI is degraded.

**Checkout reliability:** A user's checkout flow touches 10+ services (catalog, cart, payment initiation, fraud check, UPI routing, notification). Circuit breakers on each hop. If fraud check is slow, bypass with a risk-scored fallback rather than making the user wait.

---

## Company-Specific Interview Prep Checklist

Before a Grafana Labs interview:
- [ ] Read the Loki architecture doc and understand the write path
- [ ] Know what TSDB blocks are and how compaction works in Mimir
- [ ] Read the Grafana Cloud status page incident history (3 recent incidents)
- [ ] Understand TraceQL and what makes it different from LogQL

Before an Uber interview:
- [ ] Understand consistent hashing and its application in distributed systems
- [ ] Know what M3DB aggregates are and why they exist
- [ ] Read the Uber Engineering blog — search for "reliability" and "SRE"
- [ ] Understand Cadence workflow patterns

Before an Atlassian interview:
- [ ] Read the public Atlassian incident post-mortems on status.atlassian.com
- [ ] Understand how multi-tenancy affects every layer of the stack
- [ ] Know what a progressive rollout looks like at scale
- [ ] Be ready to discuss Bitbucket Pipelines reliability specifically

Before a Razorpay/PhonePe interview:
- [ ] Know UPI architecture end-to-end (NPCI, PSP, issuer bank)
- [ ] Understand PCI-DSS and RBI data localization requirements
- [ ] Know how payment retries differ from API retries (idempotency keys are mandatory)
- [ ] Be ready to discuss festival traffic scaling with specific numbers

## Debugging Company-Specific Preparation

Company-specific prep fails when candidates know the technology but not the operational challenges — interviewers notice immediately when you've read the docs but haven't thought about the failure modes.

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| Grafana Labs answer focuses on Grafana dashboards instead of Loki/Mimir/Tempo | Confused Grafana (the visualization tool) with Grafana Cloud (the managed observability platform) | Study the write path for each of the three LGTM components; understand what goes wrong at scale (ingester memory, ring consistency, TraceQL OOMs) |
| Uber answer is generic distributed systems theory | No knowledge of M3DB, uSPF, DOSA, or Cadence — Uber-specific infrastructure | Read the Uber Engineering blog; understand why Uber built custom internal tools instead of using off-the-shelf solutions |
| Atlassian answer doesn't address multi-tenancy | Treats Jira Cloud like a single-tenant deployment | Understand noisy-neighbor isolation, per-tenant rate limiting, and what "feature cohort rollout" means at millions of tenants |
| Razorpay/PhonePe answer lacks RBI compliance context | Generic payment system knowledge without Indian regulatory specifics | Memorize the five RBI compliance requirements; understand how they constrain architecture decisions (data localization, audit logs, incident filing) |
| Festival traffic scaling answer is vague | No specific numbers, no mention of pre-scaling timeline or degradation playbook | Give the 6-step festival preparation playbook with specific timelines (load test 4 weeks before, pre-scale 24h before) |
| Cannot name a recent incident from the target company | Didn't read the status page history before the interview | Read the last 3 public incidents on status.atlassian.com or equivalent; understand what failed and what the resolution was |
| Questions asked to the interviewer are generic | Prepared generic SRE questions rather than company-specific operational questions | Use the high-signal questions in Module 7 as a template; tailor them to what you've learned about the company's specific challenges |

### Diagnose each

```bash
# Review Atlassian public incident history
curl -s https://status.atlassian.com/history.json | \
  jq '.incidents[:3] | .[] | {name: .name, impact: .impact, resolved_at: .resolved_at}'

# Check Uber Engineering blog for recent SRE/reliability posts
curl -s "https://www.uber.com/en-IN/blog/engineering/" | \
  grep -o '"title":"[^"]*"' | head -20

# Verify target company salary bands before negotiation
# Reference: levels.fyi for Grafana Labs, Uber, Atlassian SRE roles
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Describe the Loki write path in four hops (Distributor → Ingester → Compactor → Object Storage) and name the two key operational failure modes an SRE at Grafana Labs must manage.
2. Explain what M3DB is, why Uber built it instead of using Prometheus remote write, and what "shared-nothing architecture" means for SRE operations.
3. Describe the "feature cohort rollout" at Atlassian — what percentage starts the rollout, how long does each cohort wait, and who makes the promote/rollback call?
4. State the five RBI compliance requirements for Indian payment gateways and explain how each one affects architecture decisions.
5. Walk through the Diwali pre-scaling playbook: state the six steps in order with their timing relative to the event date.
6. Explain Atlassian's "noisy neighbor" problem in multi-tenancy and the two mechanisms used to protect unaffected tenants.
7. Describe Uber's "region-first" data model — what happens to in-flight trips when a region goes down?
8. Name and explain Uber's three key internal infrastructure components (M3DB, uSPF, DOSA) and state what production failure mode each one presents for an SRE.

➡ Continue to the SRE Interview challenge set — practice incident simulation and postmortem writing under time pressure
