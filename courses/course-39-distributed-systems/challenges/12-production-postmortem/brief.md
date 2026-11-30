# Challenge 12 — Production Post-Mortem: Cascading Failure Analysis

**Difficulty: Hard.**

The best distributed systems engineers are not the ones who write the most sophisticated code — they are the ones who can read a failure and immediately see the chain of events that made it inevitable.

You have been handed the post-mortem from a real (fictional) production incident at **Merkato**, a fintech company. The on-call team spent 4 hours restoring service. Your job is to read it and extract the lessons.

## Mission

After reading the post-mortem (placed in your work directory by setup.sh), answer the questions in `analysis.md`:

1. **Root cause**: What single change or condition triggered the cascade?
2. **Three contributing factors**: What three pre-existing architectural weaknesses amplified the trigger into a 4-hour outage?
3. **Two architectural remedies**: What two specific architectural changes would have contained the blast radius?

The flag is embedded in `answers.md` which you can read after working through the post-mortem.

## Setup

```bash
bash courses/course-39-distributed-systems/challenges/12-production-postmortem/setup.sh
cd ~/.kube-dojo-work/course-39/12-production-postmortem
cat postmortem.md
```

## Why This Is Hard

Cascading failures have multiple plausible explanations. The post-mortem contains:
- Red herrings (a database slow query that looks like the root cause but is itself a symptom)
- Timing data that rules out some hypotheses
- An architectural decision from 18 months ago that is the actual amplifier

You need to reason about causality, not just correlation. The question "which alarm fired first?" is not the same as "what caused the failure?"

## Scoring

This is a discovery challenge. The flag is revealed when you identify the correct root cause and contributing factors. Work through the post-mortem, then read `answers.md`.
