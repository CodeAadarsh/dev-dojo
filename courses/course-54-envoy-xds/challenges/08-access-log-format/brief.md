# Access Log Forensics: Find the Flag

Envoy's access log is your most reliable source of truth for every request that passed through the proxy. But the default log format doesn't include custom request headers — you have to configure it explicitly. The flag for this challenge is hidden in a specific access log line, only visible if you configure the right format and make the right request.

## Context

Envoy is running with **no custom access log format** (the default Envoy log format omits the `x-request-id` header value). The access_log config block is commented out in the ConfigMap.

## Mission

1. Edit `envoy-alog-config` and uncomment the `access_log` block
2. The format string must include `%REQ(x-request-id)%` so the `x-request-id` header value appears in every log line
3. Restart Envoy
4. Send a request with the magic `x-request-id` header (the flag is the header value)
5. Find the flag in `kubectl logs`

## Hint

The magic `x-request-id` to send is a valid KUBE{...} token. Look carefully at the access log line format after enabling it.

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/08-access-log-format/verify.sh
```
