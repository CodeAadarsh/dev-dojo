# SRE Interview Mastery — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Topics:** sre, interview, career, grafana, uber, atlassian

---

## About This Course

Crack SRE-2 interviews at Grafana Labs, Uber, Atlassian, Razorpay, and Microsoft. Eight modules cover the full interview surface: SLI/SLO/error-budget math, incident command and blameless postmortems, multi-window burn-rate alerting, back-of-envelope capacity sizing, reliability system design patterns, STAR-method behavioral answers, and company-specific deep dives into Loki/Mimir, uSPF/M3DB, Jira multi-tenancy, and payment-gateway RBI compliance. Ten hands-on challenges move from writing PrometheusRules to building Grafana OnCall schedules, ensuring every answer you give in an interview maps to real production muscle memory.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Module 1 — SRE Fundamentals Review


### Module 02: Module 2 — Incident Command Mastery


### Module 03: Module 3 — Postmortem Craft


### Module 04: Module 4 — Error Budget Policies


### Module 05: Module 5 — Capacity Planning for Interviews


### Module 06: Module 6 — System Design for SRE


### Module 07: Module 7 — Behavioral FAANG SRE


### Module 08: Module 8 — Company-Specific Deep Dive


---

## Challenges

This course has **10 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | SLO Burn Rate Alerting | Hard | verifier | 60 min | 150 pts |
| 2 | Error Budget Calculation | Medium | verifier | 40 min | 100 pts |
| 3 | Postmortem Timeline Reconstruction | Medium | discovery | 35 min | 100 pts |
| 4 | Capacity Envelope Math | Hard | verifier | 45 min | 150 pts |
| 5 | Circuit Breaker Implementation | Hard | verifier | 55 min | 150 pts |
| 6 | Toil Automation Script | Medium | verifier | 30 min | 100 pts |
| 7 | Incident Runbook — Loki PVC Fix | Hard | verifier | 50 min | 150 pts |
| 8 | SRE System Design Rubric | Hard | discovery | 60 min | 150 pts |
| 9 | Grafana OnCall Setup | Insane | verifier | 90 min | 200 pts |
| 10 | Full Multi-Window SLO System | Insane | verifier | 90 min | 200 pts |

### Challenge Objectives

**1. SLO Burn Rate Alerting:** Deploy multi-window burn rate alerting rules (1h and 6h windows) for a sample app generating errors. Verify correct burn rate thresholds on both windows.
**2. Error Budget Calculation:** Write a Python script that reads a 30-day availability CSV log and calculates the remaining error budget percentage.
**3. Postmortem Timeline Reconstruction:** Reconstruct an incident timeline from a mock log file to find the exact timestamp of root cause discovery where the flag is embedded.
**4. Capacity Envelope Math:** Write a capacity_plan.md that correctly calculates storage requirements for a 100M user event log system with the specific calculated total showing 135 TB.
**5. Circuit Breaker Implementation:** Configure an Envoy outlier detection circuit breaker for a flaky service deployed in Kubernetes. Verify the breaker configuration is present with correct consecutive error threshold and ejection percent.
**6. Toil Automation Script:** Write a bash script that automates label rotation on 50 pods in a namespace, eliminating a recurring manual SRE task.
**7. Incident Runbook — Loki PVC Fix:** Fix a broken Loki deployment (missing PVC) and write a runbook.md documenting the diagnosis and fix procedure.
**8. SRE System Design Rubric:** Create a system design document with the required sections for a 99.99% payment gateway. The flag is in the hints file, unlocked when your design doc has all required sections.
**9. Grafana OnCall Setup:** Deploy Grafana OnCall and configure an on-call schedule with rotation, an escalation chain, and a webhook integration.
**10. Full Multi-Window SLO System:** Create a full SLO system with 1h/6h/3d/30d burn rate PrometheusRules and a Grafana dashboard ConfigMap for a service with recording rules already deployed.

---

## Suggested Learning Order

```
Module 1: Module 1 — SRE Fundamentals Review
  ↓
Module 2: Module 2 — Incident Command Mastery
  ↓
Module 3: Module 3 — Postmortem Craft
  ↓
Module 4: Module 4 — Error Budget Policies
  ↓
Module 5: Module 5 — Capacity Planning for Interviews
  ↓
Module 6: Module 6 — System Design for SRE
  ↓
Module 7: Module 7 — Behavioral FAANG SRE
  ↓
Module 8: Module 8 — Company-Specific Deep Dive
  ↓
Challenge 1: SLO Burn Rate Alerting
  ↓
Challenge 2: Error Budget Calculation
  ↓
Challenge 3: Postmortem Timeline Reconstruction
  ↓
Challenge 4: Capacity Envelope Math
  ↓
Challenge 5: Circuit Breaker Implementation
  ↓
Challenge 6: Toil Automation Script
  ↓
Challenge 7: Incident Runbook — Loki PVC Fix
  ↓
Challenge 8: SRE System Design Rubric
  ↓
Challenge 9: Grafana OnCall Setup
  ↓
Challenge 10: Full Multi-Window SLO System
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
