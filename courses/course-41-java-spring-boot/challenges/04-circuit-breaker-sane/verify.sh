#!/usr/bin/env bash
# Verifier for "Circuit Breaker Sanity".
# Writes a hidden concurrent-load test, runs it, prints flag only on pass.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/04-circuit-breaker-sane"
FLAG='KUBE{bulkhead_contains_the_blast}'
HIDDEN_TEST="$WORK/src/test/java/com/dojo/cb/VerifyCbTest.java"

fail() { echo "✗ $1"; exit 1; }

command -v mvn >/dev/null 2>&1 || fail "Maven not found — install it first (brew install maven)"
[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/src/main/java/com/dojo/cb/PaymentController.java" ] || fail "PaymentController.java not found — run setup.sh first"

trap 'rm -f "$HIDDEN_TEST"' EXIT

cat > "$HIDDEN_TEST" << 'TESTEOF'
package com.dojo.cb;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.ResponseEntity;

import java.util.ArrayList;
import java.util.List;
import java.util.concurrent.CompletableFuture;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.TimeUnit;
import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Hidden verifier — fires 20 concurrent requests and asserts that the
 * circuit breaker + bulkhead causes fast-fails rather than 2s blocks.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class VerifyCbTest {

    @LocalServerPort
    private int port;

    @Autowired
    private TestRestTemplate restTemplate;

    @Test
    void concurrent_requests_complete_fast_with_circuit_breaker() throws Exception {
        int totalRequests = 20;
        long maxAllowedMs = 3000L;
        int minFastResponses = 15;

        ExecutorService executor = Executors.newFixedThreadPool(totalRequests);
        List<CompletableFuture<Long>> futures = new ArrayList<>();

        for (int i = 0; i < totalRequests; i++) {
            CompletableFuture<Long> future = CompletableFuture.supplyAsync(() -> {
                long start = System.currentTimeMillis();
                try {
                    ResponseEntity<String> response = restTemplate.getForEntity(
                        "http://localhost:" + port + "/pay", String.class);
                    long elapsed = System.currentTimeMillis() - start;

                    // Each response must be 200 or 503 — not 500 (unhandled exception)
                    assertTrue(
                        response.getStatusCode().is2xxSuccessful() ||
                        response.getStatusCodeValue() == 503,
                        "Response must be 200 or 503, got: " + response.getStatusCode()
                    );

                    return elapsed;
                } catch (Exception e) {
                    return System.currentTimeMillis() - start;
                }
            }, executor);
            futures.add(future);
        }

        executor.shutdown();
        boolean allDone = executor.awaitTermination(30, TimeUnit.SECONDS);
        assertTrue(allDone, "Requests did not complete within 30 seconds — thread exhaustion?");

        AtomicInteger fastCount = new AtomicInteger(0);
        long totalElapsed = 0;

        for (CompletableFuture<Long> future : futures) {
            long elapsed = future.get();
            totalElapsed += elapsed;
            if (elapsed < maxAllowedMs) {
                fastCount.incrementAndGet();
            }
        }

        System.out.println("Fast responses (< 3s): " + fastCount.get() + " / " + totalRequests);
        System.out.println("Average response time: " + (totalElapsed / totalRequests) + "ms");

        assertTrue(fastCount.get() >= minFastResponses,
            "Expected at least " + minFastResponses + " of " + totalRequests +
            " requests to complete in under 3s. Got: " + fastCount.get() +
            ". Without circuit breaker + bulkhead, most requests block for 2s each.");
    }

    @Test
    void service_is_still_responsive_after_load() throws Exception {
        // Fire some load first to trip the circuit breaker
        ExecutorService executor = Executors.newFixedThreadPool(10);
        List<CompletableFuture<Void>> warmup = new ArrayList<>();
        for (int i = 0; i < 10; i++) {
            warmup.add(CompletableFuture.runAsync(() ->
                restTemplate.getForEntity("http://localhost:" + port + "/pay", String.class),
                executor));
        }
        executor.shutdown();
        executor.awaitTermination(15, TimeUnit.SECONDS);

        // After load, the app should still respond (not deadlocked)
        long start = System.currentTimeMillis();
        ResponseEntity<String> response = restTemplate.getForEntity(
            "http://localhost:" + port + "/pay", String.class);
        long elapsed = System.currentTimeMillis() - start;

        assertTrue(
            response.getStatusCode().is2xxSuccessful() ||
            response.getStatusCodeValue() == 503,
            "Post-load: expected 200 or 503, got: " + response.getStatusCode()
        );
        assertTrue(elapsed < 3000,
            "Post-load: response took " + elapsed + "ms — service appears stuck");
    }
}
TESTEOF

cd "$WORK"
mvn -q dependency:go-offline 2>/dev/null || true

echo "Running concurrent load test (20 parallel requests — may take up to 30s)..."

if mvn -q test -Dtest=VerifyCbTest 2>&1; then
  echo
  echo "All checks passed. Submit this flag in the platform:"
  echo
  echo "    $FLAG"
else
  fail "one or more checks failed — add @CircuitBreaker + @Bulkhead to PaymentController and retry"
fi
