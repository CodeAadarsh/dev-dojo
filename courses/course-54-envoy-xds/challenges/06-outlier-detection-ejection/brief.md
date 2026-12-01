# Outlier Detection: Eject the Bad Endpoint

One of your two backend pods is returning 500 on every request. Without outlier detection, Envoy's round-robin load balancer sends every other request to the bad pod — 50% error rate. With outlier detection configured to eject after 3 consecutive 5xx responses, the bad pod is automatically removed from rotation.

## Context

The `mixed_backends` cluster has two static endpoints: `good-backend` (200) and `bad-backend` (500). No `outlier_detection` block is configured.

## Mission

Add `outlier_detection` to the `mixed_backends` cluster with:
- `consecutive_5xx: 3` — eject after 3 consecutive 500 responses
- `base_ejection_time: 30s` — keep ejected for 30 seconds
- `max_ejection_percent: 50` — don't eject more than 50% of endpoints
- `enforcing_consecutive_5xx: 100` — always enforce (100%)

Send enough requests (at least 6 — round-robin will hit the bad backend 3 times in 6 requests) to trigger ejection.

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/06-outlier-detection-ejection/verify.sh
```
