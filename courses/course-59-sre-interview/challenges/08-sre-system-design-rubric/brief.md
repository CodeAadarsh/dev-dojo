# Challenge 08 — SRE System Design Rubric

## Scenario

You are in a Grafana Labs SRE-2 final interview. The interviewer hands you this prompt:

> "Design a 99.99% available payment gateway capable of handling 1M TPS peak throughput."

Your task: create a structured design document that covers all the sections an SRE interviewer evaluates.

## Setup

Run `setup.sh` to create the work directory with the prompt file and a hints file (the hints file is locked until your design doc meets the rubric).

## Your Task

Write your design document at:
```
~/.kube-dojo-work/sre-interview/08-sre-system-design-rubric/design_doc.md
```

## Required Sections

The design doc must include **all** of these sections (exact headers):

```
## Capacity Planning
## Failure Modes
## SLOs
## Reliability Mechanisms
## Observability
```

Each section must have substantive content (not just a header with no content).

## Finding the Flag

Once your `design_doc.md` is written with all required sections, run:

```bash
bash ~/.kube-dojo-work/sre-interview/08-sre-system-design-rubric/unlock_hints.sh
```

This script checks your design doc and, if it passes, displays the hints file containing the flag.

## What Makes a Strong Design

An SRE interviewer scores on:
1. **Capacity Planning**: Does the candidate show the math? 1M TPS × event size, storage, peak vs. average traffic.
2. **Failure Modes**: At least 3 specific failure scenarios with user impact and mitigation per scenario.
3. **SLOs**: Specific numbers. 99.99% availability, latency p99 < 500ms, etc.
4. **Reliability Mechanisms**: Idempotency, circuit breakers, retries, multi-region.
5. **Observability**: The four golden signals, specific alert thresholds.
