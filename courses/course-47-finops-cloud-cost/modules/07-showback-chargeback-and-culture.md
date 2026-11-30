# Showback, Chargeback, and Culture

When Monzo, the UK challenger bank, implemented team-level cost dashboards in 2021, they found that two teams — out of roughly 60 — accounted for 40% of total infrastructure spend. Neither team knew. The costs were invisible to them because invoices went to a central finance account and budgets were managed by the platform team. After implementing showback (making each team's cost visible to the team), both teams voluntarily rightsized their workloads within two quarters — no mandate required. The savings came not from enforcement but from visibility: engineers who saw their team's spend as a weekly KPI in their stand-up treated cost the same way they treated latency and error rates.

FinOps is ultimately a culture problem dressed as a technical problem. The tooling — cost allocation, anomaly detection, tagging, CI/CD cost gates — exists to create feedback loops that change engineering behavior. This module covers how to build those loops and what to measure to know they are working.

---

## 1. Showback vs Chargeback

The two models for communicating cloud costs to teams differ in consequences:

```
┌─────────────────────────────────────────────────────────────────────────┐
│                     SHOWBACK vs CHARGEBACK                              │
│                                                                         │
│  SHOWBACK                           CHARGEBACK                          │
│  ──────────                         ──────────                          │
│  Show team their cost               Bill team for their cost            │
│  Informational only                 Financial consequences              │
│  Budget stays centralized           Budget owned by team                │
│  No approval needed to implement    Requires finance process change     │
│  Builds awareness                   Creates accountability              │
│  Good starting point                Good at FinOps maturity Level 2+    │
│                                                                         │
│  Risk: "interesting but not my      Risk: "gaming the allocation"       │
│  problem"                           (shifting cost to shared buckets)   │
└─────────────────────────────────────────────────────────────────────────┘
```

**When to use showback:**
- First 6-12 months of a FinOps practice: teams need to trust the data before they accept financial consequences based on it
- When tagging is incomplete (you cannot charge what you cannot attribute)
- For shared platform costs (logging infrastructure, service mesh, cluster overhead)

**When to move to chargeback:**
- Tagging coverage is >90% (most costs are attributable to a team or service)
- Teams have had 2+ quarters of showback and understand their cost drivers
- Finance and engineering leadership are aligned on the billing model
- Clear escalation process exists for disputed charges

**The allocation model must be documented and stable.** The most common reason chargeback programs fail is that the allocation formula changes month-to-month, teams cannot predict their bills, and cost accountability becomes a trust problem rather than an engineering problem. Document:
- How shared cluster overhead is split (equally per namespace? proportionally to usage? split to a central bucket?)
- How idle cost is handled (attributed or ring-fenced?)
- How spot savings are accounted (at effective rate or on-demand equivalent?)

---

## 2. Cost Anomaly Detection

A monthly invoice review catches cost anomalies 30 days late. By then, the engineer who made the change is on a different problem, and the blast radius is a month's worth of wasted spend. Anomaly detection catches the problem within hours.

**Alert tiers:**

```
Tier 1: Absolute threshold
  Alert: cost > $X/day for service Y
  Latency: triggers within 24 hours of issue
  Use for: known expensive services with stable costs

Tier 2: Percent change over rolling window
  Alert: 7-day rolling average cost increased > 20% week-over-week
  Latency: triggers after a 7-day window completes
  Use for: services with weekly seasonality (business hours vs weekend)

Tier 3: Statistical anomaly (z-score)
  Alert: cost is > 3 standard deviations above 30-day mean
  Latency: triggers when anomaly persists for 2+ days
  Use for: services with predictable patterns (reduces false positives)
```

**AWS Cost Anomaly Detection** implements Tier 3 automatically. It uses a machine learning model trained on your historical spend to detect anomalies per service, linked account, or cost allocation tag. Configure via the AWS Console under AWS Cost Management → Cost Anomaly Detection.

**Self-hosted anomaly detection with Grafana:**

If using the LGTM stack, build cost anomaly alerts over the CloudWatch/billing data pushed into Mimir:

```yaml
# Example Grafana alerting rule (PromQL)
- alert: CostAnomalyDetected
  expr: |
    (
      sum by (team) (kube_cost_daily_usd{team!=""})
    )
    >
    (
      avg_over_time(sum by (team) (kube_cost_daily_usd{team!=""})[30d:1d])
      + 2 * stddev_over_time(sum by (team) (kube_cost_daily_usd{team!=""})[30d:1d])
    )
  for: 2d
  labels:
    severity: warning
  annotations:
    summary: "Cost anomaly: team {{ $labels.team }} spend is >2σ above 30-day mean"
    description: "Current: ${{ $value | printf \"%.2f\" }}/day"
```

**What to alert on:**

| Signal | Alert threshold | Action |
|--------|----------------|--------|
| New NAT gateway appearing | Any | Investigate immediately — potential misconfig |
| EC2 cost +20% week-over-week | 7-day rolling | Check for new untagged instances |
| S3 egress +100% | 24-hr delta | Check for misconfigured data export |
| Orphaned EBS volumes | > $50/month | Automated cleanup candidate |
| Reserved Instance utilization < 70% | Monthly | Review commitment sizing |

---

## 3. Budgets and Alerts

A budget is a financial threshold with a notification. It is the minimum viable FinOps control: without a budget, the first time anyone knows about a cost problem is the invoice.

**AWS Budgets — the four budget types:**

```
1. Cost budget: alert when spend exceeds $X
   Example: team-a production cluster > $5,000/month → alert at 80%, 100%, 110%

2. Usage budget: alert on specific usage metrics
   Example: EC2 running hours > 10,000/month
   Use for: catching unintended instance starts, not just cost

3. Savings Plans utilization budget: alert when SP utilization drops below Y%
   Example: Compute SP utilization < 70% → alert
   Use for: detecting over-commitment

4. Savings Plans coverage budget: alert when on-demand spend exceeds X% of total
   Example: on-demand coverage < 60% of spend → alert
   Use for: detecting under-commitment growth
```

**Budget alert structure for a Kubernetes team:**

```
Budget hierarchy:
  AWS Account total:          $50,000/month → alert at 90% ($45k)
  ├── Production cluster:     $30,000/month → alert at 85% ($25.5k)
  │   ├── team-a tag:         $8,000/month  → alert at 85% ($6.8k)
  │   ├── team-b tag:         $12,000/month → alert at 85% ($10.2k)
  │   └── platform overhead:  $10,000/month → alert at 85% ($8.5k)
  └── Staging + dev:          $20,000/month → alert at 70% ($14k)
      └── dev (auto-shutdown): $5,000/month → alert at 50% ($2.5k)
```

**Alert routing:** budget alerts go to:
- Pagerduty/OpsGenie (for >100% over budget)
- Slack #finops-alerts channel (for >80% threshold)
- Engineering manager + tech lead (for monthly summary with trend)

---

## 4. Tagging and Labeling Strategy

Tags (AWS) and labels (GCP/K8s) are the mechanism for cost attribution. Without a consistent tagging strategy, every resource is an orphan in the bill.

**The minimum viable tag set:**

```
Required on every resource:
  team       = "platform" | "data" | "api" | "ml"
  service    = "order-processor" | "data-pipeline" | ...
  env        = "production" | "staging" | "development"
  cost-center = "eng-platform" | "eng-data" | ...

Recommended:
  owner      = email or Slack handle of the team owning the resource
  managed-by = "terraform" | "helm" | "manual"
  created-at = ISO 8601 date (for lifecycle tracking)
```

**Kubernetes resource tagging via label inheritance:**

In Kubernetes, pod labels propagate to cost allocation tools (Kubecost reads them). The team label on a namespace flows to all pods and their cost:

```yaml
# Namespace with team label
apiVersion: v1
kind: Namespace
metadata:
  name: team-a-production
  labels:
    team: "team-a"
    env: "production"
    cost-center: "eng-api"
```

**Tagging enforcement:**

Untagged resources are invisible to cost allocation. Enforce tagging with:
1. **AWS Config rule `required-tags`**: marks non-compliant resources, triggers notification or auto-remediation
2. **IAM policy conditions**: deny EC2 RunInstances if required tags are absent
3. **Terraform pre-commit hooks**: fail `terraform plan` if required tags are missing from any resource

```hcl
# Terraform variable with validation (enforces tag schema at plan time)
variable "required_tags" {
  type = object({
    team        = string
    service     = string
    env         = string
    cost-center = string
  })
  validation {
    condition     = contains(["production", "staging", "development"], var.required_tags.env)
    error_message = "env must be production, staging, or development"
  }
}
```

**The 90% tagging target:**

Achieving 100% tagging is unrealistic (Lambda functions, managed service internal resources, and some AWS-managed components cannot be tagged). A target of 90%+ attributable spend is achievable and sufficient. Track tagging coverage as a FinOps KPI:

```
tagging_coverage = attributable_spend / total_spend × 100%
```

---

## 5. The FinOps KPIs

FinOps maturity is measured by a small set of KPIs reviewed in engineering retrospectives alongside latency, error rate, and availability:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                        FINOPS KPI DASHBOARD                                 │
│                                                                              │
│  Unit Cost KPIs (cost per unit of value)                                    │
│  ──────────────────────────────────────────────────────────────────────      │
│  cost_per_1000_requests   = monthly_infra_cost / (monthly_requests / 1000) │
│  cost_per_gb_ingested     = pipeline_cost / monthly_gb_processed            │
│  cost_per_active_user     = total_infra / monthly_active_users              │
│                                                                              │
│  Efficiency KPIs                                                             │
│  ──────────────────────────────────────────────────────────────────────      │
│  cluster_efficiency       = allocated_capacity / total_capacity              │
│  request_utilization      = p99_usage / cpu_requests (target: >60%)         │
│  bin_packing_coefficient  = nodes_running / nodes_minimum                   │
│                                                                              │
│  Commitment KPIs                                                             │
│  ──────────────────────────────────────────────────────────────────────      │
│  ri_sp_coverage           = committed_spend / total_compute_spend           │
│  ri_sp_utilization        = actual_usage / committed_capacity               │
│  waste_rate               = idle_cost / total_cluster_cost                  │
│                                                                              │
│  Governance KPIs                                                             │
│  ──────────────────────────────────────────────────────────────────────      │
│  tagging_coverage         = attributable_spend / total_spend                │
│  anomaly_detection_rate   = anomalies_caught_in_24hr / total_anomalies      │
│  optimization_velocity    = cost_actions_completed / cost_actions_identified│
└─────────────────────────────────────────────────────────────────────────────┘
```

**Unit cost regression detection (from Challenge 08):**

The challenge models a June anomaly where costs grew 76% while traffic grew 10%:
```
Healthy: cost grows proportional to traffic
  Month-over-month cost growth: 10% → expected
  Month-over-month unit cost change: 0% → no regression

Unhealthy (June scenario):
  Traffic growth: 10%
  Cost growth: 76%
  Unit cost regression: (new_cost/new_volume) / (old_cost/old_volume) - 1
                       = (1.76 × old_cost) / (1.10 × old_volume) / (old_cost/old_volume) - 1
                       = (1.76 / 1.10) - 1
                       = 1.60 - 1 = 60% unit cost regression

A 60% unit cost regression triggers immediate investigation:
  - Was a new service added with no cost optimization?
  - Did observability cost spike (new high-cardinality metric)?
  - Did a spot fleet revert to on-demand?
```

---

## 6. Embedding Cost in CI/CD

FinOps remains reactive if it only lives in dashboards and monthly reviews. Embedding cost estimation into the CI/CD pipeline makes it proactive — engineers see cost projections before merging changes.

**Cost estimation on pull request:**

A CI pipeline step that estimates the monthly cost delta for a Kubernetes manifest change:

```bash
#!/usr/bin/env bash
# cost-estimate.sh — called by CI on every PR modifying Helm charts or K8s manifests

# Infracost: estimates Terraform cost changes
# Install: https://github.com/infracost/infracost
infracost diff \
  --path . \
  --format json \
  --out-file /tmp/infracost.json

# Extract monthly delta
delta=$(python3 -c "
import json
with open('/tmp/infracost.json') as f:
    data = json.load(f)
delta = data['diffTotalMonthlyCost']
print(f'Monthly cost delta: \${delta:+.2f}')
")
echo "$delta"

# Post as PR comment
gh pr comment $PR_NUMBER --body "**FinOps estimate**: $delta/month"
```

**Cost gates — blocking merges on excessive cost increases:**

```yaml
# .github/workflows/cost-gate.yml
- name: Check cost delta
  run: |
    delta=$(python3 parse_infracost.py /tmp/infracost.json)
    if (( $(echo "$delta > 500" | bc -l) )); then
      echo "ERROR: This change increases monthly cost by \$$delta (threshold: \$500)"
      echo "Requires FinOps team approval before merge"
      exit 1
    fi
```

**What to instrument in the pipeline:**

| Change type | Cost check | Threshold |
|-------------|-----------|-----------|
| New Deployment added | Estimate monthly node cost | Warn if > $200/month |
| CPU request increase | Compute delta × replica count × hours | Block if > $500/month |
| Retention policy change | Storage cost delta (new_days - old_days) × daily_volume | Warn if > $100/month |
| New metric with high cardinality | Estimate series count × $0.15/1000 | Block if > $50/month |
| New NAT gateway | Flat alert | Always alert (usually a mistake) |

---

## 7. FinOps as a Practice: The Maturity Model

The FinOps Foundation defines three maturity levels:

```
CRAWL (months 0-6)
  Visibility: AWS Cost Explorer, basic tags on EC2
  Accountability: central finance team owns the bill
  Process: monthly invoice review
  KPIs: none
  Outcome: awareness of total cost, no team-level attribution
  
WALK (months 6-18)
  Visibility: Kubecost/OpenCost deployed, team-level showback
  Accountability: team leads have read access to their team's cost dashboard
  Process: bi-weekly cost review in engineering standups
  KPIs: cluster efficiency, unit cost per service
  Outcome: teams can explain their costs, quick wins identified

RUN (months 18+)
  Visibility: real-time cost dashboards, anomaly detection, cost-in-CI
  Accountability: chargeback to team budgets, engineers own cost KPIs
  Process: cost reviews in sprint planning, cost estimation on PRs
  KPIs: full KPI set (unit cost, efficiency, commitment coverage, waste %)
  Outcome: cost regressions caught in hours, optimization as default engineering behavior
```

**The FinOps team model:**

A FinOps function does not replace engineering ownership. It enables it:

```
Platform/FinOps team responsibilities:
  - Maintain Kubecost/OpenCost tooling
  - Define and enforce tagging policy
  - Run monthly FinOps review with engineering leads
  - Own commitment purchasing decisions (RI/SP)
  - Set anomaly alert thresholds

Engineering team responsibilities:
  - Review team cost dashboard weekly
  - Set resource requests to p99+headroom (not arbitrary values)
  - Justify new services' cost projections in design reviews
  - Respond to anomaly alerts within SLO
  - Participate in monthly FinOps review with data
```

**The monthly FinOps review ritual:**

The monthly review is 60 minutes, structured:
1. KPI review (15 min): unit cost trend, cluster efficiency, commitment coverage — are they improving?
2. Top 5 cost lines (10 min): what is the biggest spend? Is it expected?
3. Anomaly post-mortems (10 min): what anomalies fired this month? What caused them?
4. Optimization pipeline (20 min): what actions are in-flight? What is next quarter's target?
5. Commitment decisions (5 min): any RIs expiring? Any new services eligible for Savings Plans?

The ritual matters as much as the tooling. FinOps practitioners report that teams who run this review consistently — even informally — achieve 2-3× more cost reduction than teams that only have dashboards.

---

## Debugging

**How to diagnose a cost culture failure:**

```bash
# 1. Check tagging coverage (AWS CLI)
aws resourcegroupstaggingapi get-resources \
  --resource-type-filters ec2:instance \
  --query 'ResourceTagMappingList[?!contains(Tags[*].Key, `team`)].[ResourceARN]' \
  --output text | wc -l
# Count of EC2 instances missing the 'team' tag

# 2. Find resources created more than 30 days ago with no "team" tag
# (Common: dev instances left running when engineer left team)
aws ec2 describe-instances \
  --filters "Name=instance-state-name,Values=running" \
  --query "Reservations[*].Instances[?!not_null(Tags[?Key=='team'].Value) && LaunchTime<'$(date -d '30 days ago' +%Y-%m-%dT%H:%M:%S)Z'].[InstanceId,LaunchTime,Tags]" \
  --output table

# 3. Find namespaces with no Kubecost label (invisible to allocation)
kubectl get namespaces -o jsonpath='{range .items[*]}{.metadata.name}{"\t"}{.metadata.labels}{"\n"}{end}' | grep -v '"team"'

# 4. Audit budget alerts — are they set?
aws budgets describe-budgets --account-id $(aws sts get-caller-identity --query Account --output text) \
  --query 'Budgets[*].[BudgetName,BudgetLimit.Amount,BudgetType]' \
  --output table
# If this returns empty, there are no budget alerts — this is a FinOps Level 0

# 5. Check optimization velocity (actions identified vs completed)
# Requires Kubecost or manual tracking
# In Kubecost: Savings → Rightsizing → filter by "unaddressed"
# If the savings recommendations list is > 3 months old without action, there is no process
```

**Three cultural failure signals:**
1. The FinOps dashboard exists but no one has opened it in 30+ days (check Grafana last-viewed stats). Tooling without process is decoration.
2. All budget alerts go to a single email address (the platform team lead). Team-level accountability requires team-level alert routing.
3. Rightsizing recommendations are accepted only when forced by a FinOps mandate, not by teams voluntarily. This signals that cost is not yet a first-class engineering concern — teams need showback + visible KPIs before they internalize it.

---

## Checkpoint

**1. What is the difference between showback and chargeback, and when should a team move from one to the other?**
Showback provides visibility into cost without financial consequences — teams see their spend but are not billed for it. Chargeback deducts team-level cloud costs from team budgets. Move to chargeback when: tagging coverage exceeds 90%, teams trust the allocation model (after 2+ quarters of showback), and finance and engineering leadership have agreed on the billing model and dispute resolution process.

**2. What is a cost anomaly alert and why is a 7-day rolling average better than a 24-hour threshold for most services?**
A cost anomaly alert fires when spend deviates significantly from expected patterns. A 24-hour threshold catches daily spikes but generates false positives for services with strong weekday/weekend patterns (a 100% cost increase on Monday vs Sunday is normal if the service scales with business hours). A 7-day rolling average captures the weekly cycle and detects anomalies relative to the same period last week.

**3. A team's monthly report shows: cost per 1,000 requests = $0.080 (up from $0.050 three months ago). Traffic grew 15% in that period. Diagnose the regression.**
Unit cost grew from $0.050 to $0.080 = 60% regression with only 15% traffic growth. The cost grew faster than traffic. Likely causes: (1) a new service was added without rightsizing; (2) observability cost spiked (high-cardinality metric added); (3) spot instances reverted to on-demand; (4) RIs expired and were not renewed; (5) a new data transfer pattern emerged (cross-AZ, NAT gateway). Start by decomposing the cost by component (compute, data transfer, storage, observability) to find which line grew.

**4. What is the minimum viable tagging schema for a Kubernetes team?**
At minimum: `team`, `service`, `env`, and `cost-center`. These four tags allow attribution to team (for showback/chargeback), service (for unit economics), environment (to separate prod from dev spend), and cost center (for finance reporting). Without `team` and `env`, cost dashboards show totals but cannot answer "which team caused this."

**5. What is the FinOps monthly review ritual and why is it as important as the dashboards?**
A 60-minute structured meeting: KPI review, top-5 cost lines, anomaly post-mortems, optimization pipeline, commitment decisions. It creates the accountability loop that makes dashboards actionable. Without the ritual, dashboards are observed but not acted upon. Teams that run regular FinOps reviews achieve 2-3× more cost reduction than teams that only have tooling, because the meeting forces a decision on every identified optimization rather than letting it age in a backlog.

**6. What is "optimization velocity" as a FinOps KPI and what does a low score indicate?**
Optimization velocity = cost actions completed / cost actions identified. A low score (many recommendations, few actioned) means the organization can find waste but lacks the process or mandate to eliminate it. Common causes: recommendations are owned by the platform team but implementing them requires application team effort (no ownership alignment); engineers see rightsizing as risky (fear of OOMKills) without a rollback plan; or FinOps findings are shared in a report but not assigned to specific owners with deadlines.
