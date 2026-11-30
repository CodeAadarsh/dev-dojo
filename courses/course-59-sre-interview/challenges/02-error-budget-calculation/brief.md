# Challenge 02 — Error Budget Calculation

## Objective

A 30-day availability log has been placed at:

```
~/.kube-dojo-work/sre-interview/02-error-budget-calculation/availability_log.csv
```

The service has an SLO of **99.9% request success rate** over the 30-day window.

Write a Python script at:
```
~/.kube-dojo-work/sre-interview/02-error-budget-calculation/calculate_budget.py
```

The script must:
1. Read `availability_log.csv`
2. Calculate the actual success rate across all 30 days
3. Calculate the error budget consumed (as a percentage of total budget)
4. Calculate the error budget remaining (as a percentage of total budget)
5. Print the remaining budget as: `Error budget remaining: XX.X%`

## CSV Format

```
date,total_requests,successful_requests
2026-11-01,100000,99850
2026-11-02,105000,104895
...
```

## Expected Output Format

Your script must print exactly:
```
Error budget remaining: 28.8%
```

(The exact value is derived from the log data provided by setup.sh.)

## Verification

Run `verify.sh` to execute your script and check the output.

## Hints

- Error budget = 1 - SLO = 0.001 (0.1%)
- Budget consumed = (1 - actual_success_rate) / (1 - SLO)
- Budget remaining = 1 - budget_consumed (expressed as percentage)
- Round to 1 decimal place
- Print format must match exactly: `Error budget remaining: 28.8%`
