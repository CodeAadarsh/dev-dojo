#!/usr/bin/env bash
# Verifier for challenge 08-observability-end-to-end.
# Runs a SpringBootTest that curls /actuator/prometheus and checks for required metrics.
set -uo pipefail

WORK="$HOME/.kube-dojo-work/course-41/08-observability-end-to-end"
FLAG='KUBE{trace_context_lights_the_path}'
HIDDEN_TEST="$WORK/src/test/java/com/dojo/obs/VerifyObsTest.java"

fail() { echo "✗ $1"; exit 1; }

command -v mvn >/dev/null 2>&1 || fail "Maven not found — install it first"
[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/src/main/java/com/dojo/obs/OrderController.java" ] || fail "OrderController.java not found — run setup.sh first"

trap 'rm -f "$HIDDEN_TEST"' EXIT

cat > "$HIDDEN_TEST" << 'TESTEOF'
package com.dojo.obs;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.http.HttpEntity;
import org.springframework.http.HttpHeaders;
import org.springframework.http.HttpStatus;
import org.springframework.http.MediaType;
import org.springframework.http.ResponseEntity;
import java.util.Map;
import static org.junit.jupiter.api.Assertions.*;

@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class VerifyObsTest {

    @Autowired
    TestRestTemplate restTemplate;

    @Test
    void prometheusEndpointExposedWithHistogramAndCustomCounter() {
        // Warm up: make POST /orders so HTTP metrics are recorded
        HttpHeaders headers = new HttpHeaders();
        headers.setContentType(MediaType.APPLICATION_JSON);
        restTemplate.postForEntity("/orders",
            new HttpEntity<>(Map.of("name", "test-order"), headers),
            Map.class);

        // Check /actuator/prometheus
        ResponseEntity<String> resp = restTemplate.getForEntity("/actuator/prometheus", String.class);

        assertEquals(HttpStatus.OK, resp.getStatusCode(),
            "/actuator/prometheus returned " + resp.getStatusCode() +
            ". Add micrometer-registry-prometheus to pom.xml and set " +
            "management.endpoints.web.exposure.include=prometheus,health in application.properties.");

        String body = resp.getBody();
        assertNotNull(body, "Prometheus response body was null");

        assertTrue(body.contains("http_server_requests_seconds_bucket"),
            "Response does not contain 'http_server_requests_seconds_bucket'. " +
            "Add: management.metrics.distribution.percentiles-histogram.http.server.requests=true");

        assertTrue(body.contains("orders_created_total"),
            "Response does not contain 'orders_created_total'. " +
            "Add Counter.builder(\"orders_created_total\").tag(\"status\",\"success\").register(meterRegistry) " +
            "to OrderController and increment it on POST /orders.");
    }
}
TESTEOF

cd "$WORK"
echo "Running observability verifier..."
if mvn -q test -Dtest=VerifyObsTest 2>&1; then
  echo
  echo "All checks passed. Submit this flag in the platform:"
  echo
  echo "    $FLAG"
else
  fail "one or more checks failed — check pom.xml, application.properties, and OrderController"
fi
