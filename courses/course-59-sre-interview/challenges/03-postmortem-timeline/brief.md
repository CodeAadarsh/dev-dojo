# Challenge 03 — Postmortem Timeline Reconstruction

## Objective

A production incident occurred on the payments-service. The incident logs, Slack messages, and monitoring events have been mixed together in a single file at:

```
~/.kube-dojo-work/sre-interview/03-postmortem-timeline/incident_log.txt
```

Your task: reconstruct the incident timeline in chronological order and identify the exact moment root cause was discovered. The flag is embedded in the log entry that describes the root cause discovery.

## Context

The log contains entries from multiple sources:
- Application logs (timestamped in UTC)
- Slack incident channel messages
- Prometheus alert events
- Deployment pipeline events
- Database query logs

Entries are intentionally out of order. You must sort them and identify the root cause.

## What to Look For

The root cause entry will contain explicit language about *why* the failure happened (not just what happened). It follows a chain: symptom → intermediate cause → root cause.

## Finding the Flag

The flag is in the form `KUBE{...}` embedded within the root cause discovery log entry.

Read the log file, sort events by timestamp, trace the causal chain, and find the entry where the engineer identifies the underlying reason for the failure.

## Hints

- Sort by UTC timestamps
- Look for the pattern: "CAUSE IDENTIFIED" or "ROOT CAUSE" in the entries
- The flag is literally in the text of the entry — grep for `KUBE{`
