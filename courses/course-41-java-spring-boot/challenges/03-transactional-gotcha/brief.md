# Transactional Self-Invocation

A post-incident review at Netflix identified a data consistency bug in the payment ledger service: audit log entries were disappearing whenever a payment failed to process. The audit log was supposed to record every attempt — success or failure — in its own independent transaction. The code looked correct. The `@Transactional(propagation = REQUIRES_NEW)` annotation was on the right method. The bug was invisible until someone read the Spring proxy documentation carefully.

## The trap

Spring's `@Transactional` works via AOP proxies. When you call `paymentService.processPayment(...)` from outside the bean, you go through the proxy — the proxy starts a transaction, then delegates to the real `PaymentService` object. So far so good.

The problem: inside `processPayment`, when the code calls `this.auditLog(...)`, it calls the method directly on the real object — not through the proxy. The proxy is bypassed. `@Transactional(propagation = REQUIRES_NEW)` on `auditLog` has no effect because the Spring interceptor never runs.

Result: `auditLog` joins the outer transaction. When `processPayment` throws and rolls back, the audit log entry rolls back with it.

```
Outside caller
     │
     ▼
 Spring Proxy  ←── @Transactional starts TX-1 here
     │
     ▼
 PaymentService.processPayment()  ← real object
     │
     ├── saves Payment (in TX-1)
     │
     ├── this.auditLog(...)  ← direct call, proxy bypassed
     │        │
     │        └── saves AuditLog (still in TX-1, NOT a new TX)
     │
     └── throw RuntimeException → TX-1 rolls back → Payment AND AuditLog gone
```

## Context

`setup.sh` plants a Spring Boot + H2 project:

```
~/.kube-dojo-work/course-41/03-transactional-gotcha/
├── pom.xml
└── src/
    ├── main/java/com/dojo/tx/
    │   ├── TxApplication.java
    │   ├── Payment.java
    │   ├── AuditLog.java
    │   ├── PaymentRepository.java
    │   ├── AuditLogRepository.java
    │   └── PaymentService.java   ← the bug lives here
    └── test/java/com/dojo/tx/
        └── SampleTest.java
```

## Mission

Fix `PaymentService` so that:

- When `processPayment("FAIL_payment")` is called:
  - The `Payment` row is **rolled back** (RuntimeException propagates from outer `@Transactional`)
  - The `AuditLog` row is **committed** in its own independent transaction (REQUIRES_NEW)

The verifier calls `processPayment("FAIL_payment")`, catches the exception, then asserts:
- `paymentRepository.count() == 0` — payment was rolled back
- `auditLogRepository.count() == 1` — audit log survived in its own transaction

## Two valid approaches

**Option A — extract an `AuditService` bean (recommended):** create a new `@Service AuditService` with the `auditLog` method, inject it into `PaymentService`, and call `auditService.auditLog(...)`. This goes through the proxy automatically.

**Option B — self-inject (acceptable):** add `@Autowired @Lazy private PaymentService self;` to `PaymentService` and call `self.auditLog(...)`. The `@Lazy` breaks the circular dependency. This is less clean but avoids creating a new class.

## Debugging

**Symptom:** `auditLogRepository.count() == 0` after the fix — the audit log still rolls back.
**Cause:** The injected `AuditService` bean's `auditLog` method is not `@Transactional(propagation = REQUIRES_NEW)`, or the AuditService class is not annotated with `@Service`.
**Fix:** Confirm the new `AuditService` is a Spring-managed bean (`@Service`) and its method has the correct propagation.

**Symptom:** `BeanCurrentlyInCreationException` with self-inject approach.
**Cause:** Circular dependency without `@Lazy`.
**Fix:** `@Autowired @Lazy private PaymentService self;` — the `@Lazy` defers injection until first use, breaking the cycle.

## Verify

```bash
bash courses/course-41-java-spring-boot/challenges/03-transactional-gotcha/verify.sh
```
