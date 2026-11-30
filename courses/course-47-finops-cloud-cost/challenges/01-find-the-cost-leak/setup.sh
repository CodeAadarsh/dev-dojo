#!/usr/bin/env bash
# Plants the fake AWS bill for "Find the Cost Leak".
# Idempotent: re-running always refreshes bill.json (the learner's answers.py is not overwritten).
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-47/01-find-the-cost-leak"
mkdir -p "$WORK"

# ── bill.json ─────────────────────────────────────────────────────────────────
cat > "$WORK/bill.json" << 'JSONEOF'
{
  "account_id": "123456789012",
  "billing_period": "2026-10",
  "total_usd": 98432.17,
  "currency": "USD",
  "note": "All prices illustrative; AWS pricing varies by region and changes over time.",
  "line_items": [
    {
      "resource_id": "i-0a1b2c3d4e5f-web-asg",
      "service": "EC2",
      "type": "OnDemandInstance",
      "instance_type": "m5.xlarge",
      "region": "us-east-1",
      "az": "us-east-1a",
      "quantity": 10,
      "unit": "instance-hours",
      "usage_hours": 730,
      "unit_price_usd": 0.192,
      "monthly_cost_usd": 1401.60,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "frontend", "service": "web"}
    },
    {
      "resource_id": "i-0b2c3d4e5f6a-api-asg",
      "service": "EC2",
      "type": "OnDemandInstance",
      "instance_type": "m5.2xlarge",
      "region": "us-east-1",
      "az": "us-east-1b",
      "quantity": 8,
      "unit": "instance-hours",
      "usage_hours": 730,
      "unit_price_usd": 0.384,
      "monthly_cost_usd": 2242.56,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "backend", "service": "api"}
    },
    {
      "resource_id": "i-0c3d4e5f6a7b-worker",
      "service": "EC2",
      "type": "SpotInstance",
      "instance_type": "m5.xlarge",
      "region": "us-east-1",
      "az": "us-east-1c",
      "quantity": 6,
      "unit": "instance-hours",
      "usage_hours": 730,
      "unit_price_usd": 0.057,
      "monthly_cost_usd": 249.78,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "data", "service": "worker"}
    },
    {
      "resource_id": "i-0d4e5f6a7b8c-stg",
      "service": "EC2",
      "type": "OnDemandInstance",
      "instance_type": "m5.large",
      "region": "us-east-1",
      "az": "us-east-1a",
      "quantity": 4,
      "unit": "instance-hours",
      "usage_hours": 730,
      "unit_price_usd": 0.096,
      "monthly_cost_usd": 280.32,
      "waste_category": "over_provisioned",
      "waste_reason": "Staging environment runs at <5% CPU; could be t3.medium at $0.0416/hr.",
      "tags": {"env": "staging", "team": "platform", "service": "api"}
    },
    {
      "resource_id": "rds-prod-aurora-cluster-01",
      "service": "RDS",
      "type": "AuroraMySQL",
      "instance_type": "db.r5.2xlarge",
      "region": "us-east-1",
      "az": "multi-az",
      "quantity": 2,
      "unit": "instance-hours",
      "usage_hours": 730,
      "unit_price_usd": 0.760,
      "monthly_cost_usd": 1109.60,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "platform", "service": "database"}
    },
    {
      "resource_id": "rds-stg-mysql-01",
      "service": "RDS",
      "type": "MySQLSingleAZ",
      "instance_type": "db.t3.medium",
      "region": "us-east-1",
      "az": "us-east-1a",
      "quantity": 1,
      "unit": "instance-hours",
      "usage_hours": 730,
      "unit_price_usd": 0.068,
      "monthly_cost_usd": 49.64,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "staging", "team": "platform", "service": "database"}
    },
    {
      "resource_id": "s3-prod-assets-bucket",
      "service": "S3",
      "type": "StandardStorage",
      "region": "us-east-1",
      "az": "regional",
      "quantity": 48000,
      "unit": "GB-month",
      "unit_price_usd": 0.023,
      "monthly_cost_usd": 1104.00,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "platform", "service": "storage"}
    },
    {
      "resource_id": "s3-logs-bucket",
      "service": "S3",
      "type": "StandardStorage",
      "region": "us-east-1",
      "az": "regional",
      "quantity": 120000,
      "unit": "GB-month",
      "unit_price_usd": 0.023,
      "monthly_cost_usd": 2760.00,
      "waste_category": "over_retained",
      "waste_reason": "Log retention set to 'forever'; 90% of data is >90 days old and never queried. Should use Glacier for logs >30 days.",
      "tags": {"env": "prod", "team": "platform", "service": "logs"}
    },
    {
      "resource_id": "s3-stg-data-bucket",
      "service": "S3",
      "type": "StandardStorage",
      "region": "us-east-1",
      "az": "regional",
      "quantity": 8000,
      "unit": "GB-month",
      "unit_price_usd": 0.023,
      "monthly_cost_usd": 184.00,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "staging", "team": "data", "service": "storage"}
    },
    {
      "resource_id": "elb-prod-api-alb",
      "service": "ELB",
      "type": "ApplicationLoadBalancer",
      "region": "us-east-1",
      "az": "multi-az",
      "usage_hours": 730,
      "unit_price_usd": 0.008,
      "lcu_hours": 14600,
      "lcu_price_usd": 0.008,
      "monthly_cost_usd": 122.64,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "platform", "service": "ingress"}
    },
    {
      "resource_id": "ebs-vol-0a1b2c3d4e-orphan",
      "service": "EBS",
      "type": "gp3Volume",
      "region": "us-east-1",
      "az": "us-east-1b",
      "quantity": 500,
      "unit": "GB-month",
      "unit_price_usd": 0.08,
      "monthly_cost_usd": 40.00,
      "waste_category": "orphaned",
      "waste_reason": "Volume in 'available' state (not attached to any instance) for 47 days; likely leftover from terminated instance.",
      "tags": {"env": "prod", "team": "unknown", "service": "unknown"}
    },
    {
      "resource_id": "ebs-vol-0b2c3d4e5f-prod",
      "service": "EBS",
      "type": "gp3Volume",
      "region": "us-east-1",
      "az": "us-east-1a",
      "quantity": 2000,
      "unit": "GB-month",
      "unit_price_usd": 0.08,
      "monthly_cost_usd": 160.00,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "platform", "service": "storage"}
    },
    {
      "resource_id": "nat-gw-use1a-prod-7f2a",
      "service": "VPC",
      "type": "NATGateway",
      "region": "us-east-1",
      "az": "us-east-1a",
      "usage_hours": 730,
      "hourly_price_usd": 0.045,
      "hourly_charge_usd": 32.85,
      "cost_breakdown": {
        "data_processing_gb": 672040,
        "data_processing_rate_per_gb": 0.045,
        "data_processing_charge_usd": 30241.80,
        "hourly_charge_usd": 32.85
      },
      "monthly_cost_usd": 30274.65,
      "waste_category": "orphaned",
      "waste_reason": "No EC2 instances or pods route traffic through this gateway. The routing tables still reference it from a migration 3 months ago. All traffic now goes through transit-gw-prod-01, but this NAT gateway was never deleted.",
      "tags": {
        "env": "prod",
        "owner": "platform-team",
        "created-by": "terraform-migration-2026-07",
        "finops-dojo": "KUBE{nat_gateway_ate_the_budget}"
      }
    },
    {
      "resource_id": "nat-gw-use1b-prod-8a3b",
      "service": "VPC",
      "type": "NATGateway",
      "region": "us-east-1",
      "az": "us-east-1b",
      "usage_hours": 730,
      "hourly_price_usd": 0.045,
      "monthly_cost_usd": 32.85,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "owner": "platform-team", "service": "networking"}
    },
    {
      "resource_id": "nat-gw-use1c-prod-9b4c",
      "service": "VPC",
      "type": "NATGateway",
      "region": "us-east-1",
      "az": "us-east-1c",
      "usage_hours": 730,
      "hourly_price_usd": 0.045,
      "monthly_cost_usd": 32.85,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "owner": "platform-team", "service": "networking"}
    },
    {
      "resource_id": "dt-ec2-to-s3-same-region",
      "service": "DataTransfer",
      "type": "EC2toS3SameRegion",
      "region": "us-east-1",
      "quantity": 50000,
      "unit": "GB",
      "unit_price_usd": 0.00,
      "monthly_cost_usd": 0.00,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"service": "data-transfer"}
    },
    {
      "resource_id": "dt-ec2-internet-egress",
      "service": "DataTransfer",
      "type": "InternetEgress",
      "region": "us-east-1",
      "quantity": 24000,
      "unit": "GB",
      "unit_price_usd": 0.09,
      "monthly_cost_usd": 2160.00,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"service": "data-transfer", "team": "platform"}
    },
    {
      "resource_id": "dt-cross-az-use1a-use1b",
      "service": "DataTransfer",
      "type": "CrossAZTransfer",
      "region": "us-east-1",
      "quantity": 85000,
      "unit": "GB",
      "unit_price_usd": 0.01,
      "monthly_cost_usd": 850.00,
      "waste_category": "suboptimal",
      "waste_reason": "Services in AZ-a and AZ-b call each other without AZ affinity; 85TB of cross-AZ traffic at $0.01/GB. Add topology.kubernetes.io/zone affinity to reduce this by 60-70%.",
      "tags": {"service": "data-transfer", "team": "platform"}
    },
    {
      "resource_id": "cloudwatch-logs-prod",
      "service": "CloudWatch",
      "type": "LogIngestion",
      "region": "us-east-1",
      "quantity": 48000,
      "unit": "GB",
      "unit_price_usd": 0.50,
      "monthly_cost_usd": 24000.00,
      "waste_category": "over_retained",
      "waste_reason": "All application DEBUG logs shipped to CloudWatch at $0.50/GB ingest + $0.03/GB storage. No sampling, no filtering. 72% of ingested data is DEBUG level, never queried in production.",
      "tags": {"env": "prod", "team": "platform", "service": "observability"}
    },
    {
      "resource_id": "route53-hosted-zones",
      "service": "Route53",
      "type": "HostedZone",
      "region": "global",
      "quantity": 12,
      "unit": "hosted-zone-month",
      "unit_price_usd": 0.50,
      "monthly_cost_usd": 6.00,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"team": "platform"}
    },
    {
      "resource_id": "acm-certificates",
      "service": "ACM",
      "type": "Certificate",
      "region": "us-east-1",
      "quantity": 8,
      "unit": "certificate-month",
      "unit_price_usd": 0.00,
      "monthly_cost_usd": 0.00,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"team": "platform"}
    },
    {
      "resource_id": "elasticache-redis-prod",
      "service": "ElastiCache",
      "type": "Redis",
      "instance_type": "cache.r6g.large",
      "region": "us-east-1",
      "quantity": 2,
      "usage_hours": 730,
      "unit_price_usd": 0.166,
      "monthly_cost_usd": 242.36,
      "waste_category": "none",
      "waste_reason": null,
      "tags": {"env": "prod", "team": "backend", "service": "cache"}
    }
  ]
}
JSONEOF

echo
echo "Work directory : $WORK"
echo
echo "Files planted:"
echo "  bill.json   — 22-line AWS monthly bill (98432 USD total)"
echo
echo "Quick start:"
echo "  cd $WORK"
echo "  python3 -c 'import json; d=json.load(open(\"bill.json\")); items=sorted(d[\"line_items\"],key=lambda x:x[\"monthly_cost_usd\"],reverse=True); [print(i[\"monthly_cost_usd\"],i[\"resource_id\"],i[\"waste_category\"]) for i in items[:5]]'"
