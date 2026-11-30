#!/usr/bin/env bash
# Verifier for "Transactional Self-Invocation".
# Writes a hidden test, runs it, prints flag only on pass.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/03-transactional-gotcha"
FLAG='KUBE{proxy_aware_transactions_win}'
HIDDEN_TEST="$WORK/src/test/java/com/dojo/tx/VerifyTxTest.java"

fail() { echo "✗ $1"; exit 1; }

command -v mvn >/dev/null 2>&1 || fail "Maven not found — install it first (brew install maven)"
[ -d "$WORK" ] || fail "Work directory missing — run setup.sh first"
[ -f "$WORK/src/main/java/com/dojo/tx/PaymentService.java" ] || fail "PaymentService.java not found — run setup.sh first"

trap 'rm -f "$HIDDEN_TEST"' EXIT

cat > "$HIDDEN_TEST" << 'TESTEOF'
package com.dojo.tx;

import org.junit.jupiter.api.BeforeEach;
import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Hidden verifier test — checks that REQUIRES_NEW actually works.
 * With the bug (self-invocation), both payment and audit log roll back together.
 * After the fix (AuditService extracted as a separate bean), the audit log
 * is committed in its own transaction even when the outer transaction fails.
 */
@SpringBootTest
class VerifyTxTest {

    @Autowired
    private PaymentService paymentService;

    @Autowired
    private PaymentRepository paymentRepository;

    @Autowired
    private AuditLogRepository auditLogRepository;

    @BeforeEach
    void cleanUp() {
        auditLogRepository.deleteAll();
        paymentRepository.deleteAll();
    }

    @Test
    void successful_payment_saves_both_payment_and_audit_log() {
        paymentService.processPayment("SUCCESS_payment");

        assertEquals(1, paymentRepository.count(),
            "Successful payment: payment should be committed");
        assertEquals(1, auditLogRepository.count(),
            "Successful payment: audit log should be committed");
    }

    @Test
    void failed_payment_rolls_back_payment_but_keeps_audit_log() {
        // processPayment("FAIL_...") throws RuntimeException
        RuntimeException thrown = assertThrows(RuntimeException.class,
            () -> paymentService.processPayment("FAIL_payment"));

        assertTrue(thrown.getMessage().contains("FAIL") || thrown.getMessage().contains("failure"),
            "Exception should mention payment failure, got: " + thrown.getMessage());

        assertEquals(0, paymentRepository.count(),
            "Failed payment: Payment row should be rolled back (outer @Transactional rolls back)");

        assertEquals(1, auditLogRepository.count(),
            "Failed payment: AuditLog should survive in its own independent transaction (REQUIRES_NEW).\n" +
            "Current count is 0 — this means self-invocation bug is still present.\n" +
            "Fix: extract auditLog() into a separate @Service bean so it goes through the proxy.");
    }

    @Test
    void multiple_failures_each_produce_one_audit_log() {
        for (int i = 0; i < 3; i++) {
            try {
                paymentService.processPayment("FAIL_payment_" + i);
            } catch (RuntimeException ignored) {
                // expected
            }
        }

        assertEquals(0, paymentRepository.count(),
            "All 3 failed payments should be rolled back");
        assertEquals(3, auditLogRepository.count(),
            "Each failed attempt should produce one committed audit log entry");
    }
}
TESTEOF

cd "$WORK"
mvn -q dependency:go-offline 2>/dev/null || true

if mvn -q test -Dtest=VerifyTxTest 2>&1; then
  echo
  echo "All checks passed. Submit this flag in the platform:"
  echo
  echo "    $FLAG"
else
  fail "one or more checks failed — fix PaymentService.processPayment() and retry"
fi
