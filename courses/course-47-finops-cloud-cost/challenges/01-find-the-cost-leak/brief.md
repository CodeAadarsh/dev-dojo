# Find the Cost Leak

Your company's AWS bill just came in at $98,432 for the month. The engineering director forwards it with one line: "Find it. Fix it."

No one on the team remembers approving that number. The previous month was $41,200. Something is very wrong.

`setup.sh` plants a JSON bill file in your work directory with 22 line items — a mix of EC2 compute, S3, RDS, data transfer, and networking charges. One line is catastrophically wasteful.

## Work directory

```
~/.kube-dojo-work/course-47/01-find-the-cost-leak/
└── bill.json    ← the monthly AWS bill
```

## Mission

1. Parse `bill.json` and find the **single line item** where `waste_category` is not `"none"` AND the monthly cost is the highest.
2. The wasteful resource has metadata that you should inspect closely — look at the `tags` field of that specific resource.
3. The flag is embedded in that resource's tags under the key `finops-dojo`.

## Bill structure

Each line item in `bill.json` has this shape:

```json
{
  "resource_id": "nat-gw-use1a-prod-7f2a",
  "service": "VPC",
  "type": "NATGateway",
  "region": "us-east-1",
  "az": "us-east-1a",
  "monthly_cost_usd": 30241.80,
  "cost_breakdown": {
    "hourly_charge": 32.85,
    "data_processing_gb": 672040,
    "data_processing_charge": 30208.95
  },
  "waste_category": "orphaned",
  "waste_reason": "No EC2 instances route traffic through this NAT gateway; it was left running after a migration.",
  "tags": {
    "env": "prod",
    "owner": "platform-team",
    "finops-dojo": "KUBE{...}"
  }
}
```

## Extraction paths

There are several ways to find the flag:

**Path 1 — Python one-liner:**
```bash
python3 -c "
import json
with open('bill.json') as f:
    bill = json.load(f)
wasteful = [item for item in bill['line_items'] if item['waste_category'] != 'none']
worst = max(wasteful, key=lambda x: x['monthly_cost_usd'])
print('Resource:', worst['resource_id'])
print('Cost:', worst['monthly_cost_usd'])
print('Tags:', worst['tags'])
"
```

**Path 2 — sort all items by cost and inspect top:**
```bash
python3 -c "
import json
with open('bill.json') as f:
    bill = json.load(f)
for item in sorted(bill['line_items'], key=lambda x: x['monthly_cost_usd'], reverse=True)[:5]:
    print(f\"\${item['monthly_cost_usd']:>10,.2f}  {item['resource_id']}  waste={item['waste_category']}\")
"
```

**Path 3 — grep for the flag pattern directly:**
```bash
grep -o 'KUBE{[^}]*}' bill.json
```
(But if you use this, re-read the solution — the grep path skips the learning.)

## Why NAT Gateways are the hidden budget-killer

AWS NAT Gateways charge two ways:
- **Hourly**: $0.045/hour per gateway × 730 hours = **$32.85/month** (baseline)
- **Data processing**: **$0.045 per GB** of traffic processed

A single misconfigured NAT gateway routing all inter-AZ traffic can easily process 500GB–1TB/day. At 672,000 GB/month ≈ 22TB/day — the kind of traffic a misconfigured service mesh can generate — the bill is $30,208 for data processing alone.

The pathological cases:
1. **Cross-AZ traffic routed via NAT**: Pods in AZ-b calling pods in AZ-a via the NAT gateway in AZ-a. Solution: use Private Link or ensure pods talk directly within-AZ.
2. **Orphaned NAT after migration**: Team migrated to a transit gateway but left the NAT gateway running. No traffic, still paying the hourly rate. Multiply by 3 AZs × 12 months = $1,183 of pure waste.
3. **All egress funneled through one gateway**: Instead of one NAT per AZ, teams sometimes use a single NAT to save money — but cross-AZ data transfer charges ($0.01/GB) may exceed the NAT savings.

## Bill context

Total bill this month: **$98,432**  
Previous month: **$41,200**  
Delta: **$57,232** — almost all from one resource

The cost breakdown in `bill.json` includes real AWS service categories:
- EC2 compute (predictable, expected)
- S3 storage and requests (expected)
- RDS (expected)
- Data transfer (the trap)
- VPC/Networking (the trap)

Look for the item where `waste_category != "none"` and the cost is orders of magnitude larger than the other wasteful items.

## Verify

Once you have the flag text from the `finops-dojo` tag, submit it in the platform.

The solution reveals: how the NAT gateway reached $30k, how to audit your own bill for similar leaks, and the five-minute fix.
