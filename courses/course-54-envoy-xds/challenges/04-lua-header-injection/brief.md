# Lua Filter: Inject x-request-id

Your observability pipeline requires every request to have an `x-request-id` header for distributed tracing correlation. Clients do not always send this header. The Lua filter is already in the filter chain — you just need to write the script.

## Context

The `envoy-lua-config` ConfigMap has an `envoy_on_request` function stub. Write it so that:
1. It reads `x-request-id` from the request headers
2. If the header is nil or empty, it adds `x-request-id` with a generated value like `dojo-<number>`

The echo server (`mendhak/http-https-echo`) reflects all received request headers in the JSON response body, so you can verify the header was injected.

## Verify

```bash
bash courses/course-54-envoy-xds/challenges/04-lua-header-injection/verify.sh
```
