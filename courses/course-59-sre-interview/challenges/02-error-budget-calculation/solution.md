# Solution — Error Budget Calculation

## calculate_budget.py

```python
import csv
import sys

CSV_PATH = __file__.replace("calculate_budget.py", "availability_log.csv")
SLO = 0.999

total_requests = 0
total_successful = 0

with open(CSV_PATH) as f:
    reader = csv.DictReader(f)
    for row in reader:
        total_requests += int(row["total_requests"])
        total_successful += int(row["successful_requests"])

actual_success_rate = total_successful / total_requests
error_budget = 1 - SLO
budget_consumed = (1 - actual_success_rate) / error_budget
budget_remaining = (1 - budget_consumed) * 100

print(f"Error budget remaining: {budget_remaining:.1f}%")
```

## The Math

```
total_requests  = 3,000,000
total_failures  = 3,000,000 - total_successful = 2,136
actual_success  = 2,997,864 / 3,000,000 = 0.999288

error_budget    = 1 - 0.999 = 0.001
budget_consumed = (1 - 0.999288) / 0.001 = 0.000712 / 0.001 = 0.712 = 71.2%
budget_remaining = (1 - 0.712) × 100 = 28.8%
```

## Place the script

```bash
cp solution.py ~/.kube-dojo-work/sre-interview/02-error-budget-calculation/calculate_budget.py
bash verify.sh
```
