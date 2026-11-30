# Solution: Find the Cost Leak

## The Answer

The wasteful resource is `nat-gw-use1a-prod-7f2a`, a NAT Gateway in us-east-1a.

**Cost**: $30,274.65/month ($30,241.80 data processing + $32.85 hourly)
**Waste type**: Orphaned — no traffic should route through it since the migration to Transit Gateway 3 months ago.

The flag is in its tags:
```json
"finops-dojo": "KUBE{nat_gateway_ate_the_budget}"
```

## Why it happened

A platform team migrated egress traffic from per-AZ NAT Gateways to a Transit Gateway in July 2026. The routing tables in the application VPCs were updated to use the transit gateway. But the old NAT gateway in us-east-1a was not deleted — Terraform state had it as "managed" but the team ran `terraform apply` with the wrong workspace, and the NAT gateway was silently excluded from the destroy plan.

Three months later, the routing table still referenced the old NAT gateway as a fallback. Traffic from pods that failed DNS resolution for the new TGW endpoint fell back to this NAT gateway — 672TB/month of fallback traffic at $0.045/GB = $30,241.80.

## How to find this in a real AWS bill

**AWS Cost Explorer** — group by Service → VPC, sort by cost. NAT Gateway data processing charges appear as "DataTransfer-In-Bytes" and "DataTransfer-Out-Bytes" under "Amazon VPC".

**AWS Cost and Usage Report (CUR)** — the most granular data:
```sql
SELECT line_item_resource_id, 
       SUM(line_item_unblended_cost) AS total_cost
FROM cur_database.cur_table
WHERE line_item_product_code = 'AmazonVPC'
  AND line_item_usage_type LIKE '%NatGateway%'
  AND billing_period = '2026-10'
GROUP BY line_item_resource_id
ORDER BY total_cost DESC;
```

**AWS CLI** — list all NAT gateways and check their state:
```bash
aws ec2 describe-nat-gateways \
  --filter "Name=state,Values=available" \
  --query 'NatGateways[*].{ID:NatGatewayId,VPC:VpcId,State:State,Created:CreateTime}' \
  --output table

# Cross-reference with VPC route tables to find which ones are actually referenced
aws ec2 describe-route-tables \
  --query 'RouteTables[*].Routes[?NatGatewayId!=null].{NatGW:NatGatewayId}' \
  --output text | sort | uniq
```

## The five-minute fix

1. Confirm no active routes reference the NAT gateway:
```bash
aws ec2 describe-route-tables \
  --filters "Name=route.nat-gateway-id,Values=nat-gw-use1a-prod-7f2a"
```

2. If no routes reference it, delete it:
```bash
aws ec2 delete-nat-gateway --nat-gateway-id nat-gw-use1a-prod-7f2a
```

3. Add a Terraform resource lifecycle policy to flag orphaned NAT gateways:
```hcl
resource "aws_cloudwatch_metric_alarm" "nat_gateway_no_traffic" {
  alarm_name  = "nat-gateway-no-traffic-${var.az}"
  metric_name = "BytesOutToDestination"
  namespace   = "AWS/NATGateway"
  statistic   = "Sum"
  period      = 86400  # 1 day
  
  dimensions = {
    NatGatewayId = aws_nat_gateway.this.id
  }
  
  threshold           = 0
  comparison_operator = "LessThanOrEqualToThreshold"
  evaluation_periods  = 7  # 7 consecutive days of zero traffic
  alarm_description   = "NAT gateway has zero traffic for 7 days — likely orphaned"
}
```

## Lessons

1. **Tag your NAT gateways** with `migration-status`, `created-by`, and `expected-traffic`. Untagged resources are invisible to FinOps.
2. **Cost anomaly detection** (AWS Budgets → Anomaly Detection) would have caught this on day 2 when the bill exceeded the previous month's daily average.
3. **The fallback routing anti-pattern**: keeping old infrastructure as "fallback" during migrations creates invisible cost traps. Use cutover dates with hard removal, not soft deprecation.
4. **At $0.045/GB, 1TB/day is $1,350/month extra** — NAT gateway data processing is not a rounding error at scale.

## Other wasteful items in this bill

The bill had two other noteworthy items:
- **CloudWatch logs ($24,000)**: DEBUG logs at full ingest rate. Fix: add a Fluentd/Fluent Bit filter to drop DEBUG before ingest. See Module 6.
- **Cross-AZ data transfer ($850)**: 85TB of cross-AZ traffic. Fix: add `topologySpreadConstraints` with zone awareness and use Kubernetes topology-aware routing. Under-appreciated at this scale — at 850GB/day this is a $306k/year problem if traffic grows 10x.
