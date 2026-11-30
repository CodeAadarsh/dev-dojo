# Solution: Access Log Forensics

## Edit the ConfigMap

```bash
kubectl edit configmap -n dojo-envoy envoy-alog-config
```

Uncomment the `access_log` block inside the `HttpConnectionManager`:

```yaml
access_log:
  - name: envoy.access_loggers.stdout
    typed_config:
      "@type": type.googleapis.com/envoy.extensions.access_loggers.stream.v3.StdoutAccessLog
      log_format:
        text_format_source:
          inline_string: "[ACCESS] %START_TIME% %REQ(:METHOD)% %REQ(X-ENVOY-ORIGINAL-PATH?:PATH)% %PROTOCOL% %RESPONSE_CODE% req-id=%REQ(x-request-id)%\n"
```

## Restart Envoy

```bash
kubectl rollout restart -n dojo-envoy deployment/envoy-alog
kubectl rollout status -n dojo-envoy deployment/envoy-alog --timeout=60s
```

## Send the Magic Request

```bash
ENVOY_POD=$(kubectl get pod -n dojo-envoy -l app=envoy-alog -o jsonpath='{.items[0].metadata.name}')
kubectl exec -n dojo-envoy "$ENVOY_POD" -- \
  wget -qO- --header='x-request-id: KUBE{access_log_xrequest_id_in_line}' localhost:10000/
```

## Find the Flag in Logs

```bash
kubectl logs -n dojo-envoy deploy/envoy-alog | grep ACCESS | grep KUBE
```

Expected output:
```
[ACCESS] 2024-01-01T00:00:00.000Z GET / HTTP/1.1 200 req-id=KUBE{access_log_xrequest_id_in_line}
```

## Run the Verifier

```bash
bash courses/course-54-envoy-xds/challenges/08-access-log-format/verify.sh
```

## Why It Works

The `%REQ(x-request-id)%` command operator substitutes the value of the `x-request-id` request header into the access log line. When you send a request with `x-request-id: KUBE{access_log_xrequest_id_in_line}`, that exact value appears in the access log. This demonstrates how Envoy's access log format with command operators can expose any request or response header, upstream address, timing data, or connection metadata for debugging and audit.
