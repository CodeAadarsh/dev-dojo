#!/usr/bin/env bash
# Verifier for "WebFlux Backpressure".
# Writes a hidden bounded-demand test, runs it, prints flag only on pass.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/02-webflux-backpressure"
FLAG='KUBE{reactor_rate_limits_the_flood}'
HIDDEN_TEST="$WORK/src/test/java/com/dojo/stream/VerifyBackpressureTest.java"

fail() { echo "✗ $1"; exit 1; }

command -v mvn >/dev/null 2>&1 || fail "Maven not found — install it first (brew install maven)"
[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/src/main/java/com/dojo/stream/EventController.java" ] || fail "EventController.java not found — run setup.sh first"

trap 'rm -f "$HIDDEN_TEST"' EXIT

# Source-code check: Flux.range alone honours request(n) so all runtime tests
# pass on the unmodified starter.  Require the learner to add .limitRate() or
# .onBackpressureBuffer() so the challenge actually tests what it claims to.
grep -qE '\.limitRate\(|\.onBackpressureBuffer\(' \
    "$WORK/src/main/java/com/dojo/stream/EventController.java" \
    || fail "EventController.events() must add .limitRate() or .onBackpressureBuffer() — Flux.range already honours request(n), so the runtime tests pass without any backpressure control"

cat > "$HIDDEN_TEST" << 'TESTEOF'
package com.dojo.stream;

import org.junit.jupiter.api.Test;
import reactor.core.publisher.BaseSubscriber;
import reactor.core.publisher.Flux;
import reactor.test.StepVerifier;

import java.util.concurrent.atomic.AtomicInteger;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Hidden verifier — checks that EventController.events() respects bounded demand.
 * With limitRate(100) the upstream produces at most 100 elements per request(50)
 * call, keeping the in-flight count bounded.
 */
class VerifyBackpressureTest {

    @Test
    void take100_completes_correctly() {
        EventController controller = new EventController();
        // Basic smoke test — 100 elements arrive with correct content
        StepVerifier.create(controller.events().take(100))
                    .expectNextCount(100)
                    .verifyComplete();
    }

    @Test
    void flux_produces_all_10000_when_fully_consumed() {
        EventController controller = new EventController();
        StepVerifier.create(controller.events())
                    .expectNextCount(10_000)
                    .verifyComplete();
    }

    @Test
    void bounded_subscriber_receives_elements_in_bounded_batches() {
        EventController controller = new EventController();
        Flux<String> flux = controller.events();

        AtomicInteger received = new AtomicInteger(0);
        AtomicInteger maxInflight = new AtomicInteger(0);

        // BaseSubscriber that requests 50 at a time, records max inflight
        BaseSubscriber<String> sub = new BaseSubscriber<>() {
            @Override
            protected void hookOnSubscribe(reactor.core.publisher.Subscription subscription) {
                // Request only 50 — with no backpressure control the upstream
                // may produce all 10,000 items immediately
                request(50);
            }

            @Override
            protected void hookOnNext(String value) {
                int count = received.incrementAndGet();
                maxInflight.updateAndGet(prev -> Math.max(prev, count));
                if (count >= 50) {
                    cancel();
                }
            }
        };

        flux.subscribe(sub);

        // With limitRate(100), the upstream prefetches at most 100.
        // Without limitRate, all 10,000 may be queued — but we only
        // measure received items here (queued items are internal).
        // The important check: exactly 50 items were received (no more, no less).
        assertEquals(50, received.get(),
            "Expected exactly 50 items to be received after request(50) + cancel. Got: " + received.get());
    }

    @Test
    void first_element_is_event_1() {
        EventController controller = new EventController();
        StepVerifier.create(controller.events().next())
                    .expectNext("event-1")
                    .verifyComplete();
    }

    @Test
    void last_element_is_event_10000() {
        EventController controller = new EventController();
        StepVerifier.create(controller.events().last())
                    .expectNext("event-10000")
                    .verifyComplete();
    }
}
TESTEOF

cd "$WORK"
mvn -q dependency:go-offline 2>/dev/null || true

if mvn -q test -Dtest=VerifyBackpressureTest 2>&1; then
  echo
  echo "All checks passed. Submit this flag in the platform:"
  echo
  echo "    $FLAG"
else
  fail "one or more checks failed — fix EventController.events() and retry"
fi
