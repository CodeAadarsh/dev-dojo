# Solution — Transactional Self-Invocation

The fix is to extract `auditLog` into a separate Spring-managed bean so the call goes through the proxy.

## Option A: Extract `AuditService` (recommended)

Create a new file `src/main/java/com/dojo/tx/AuditService.java`:

```java
package com.dojo.tx;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

@Service
public class AuditService {

    @Autowired
    private AuditLogRepository auditLogRepository;

    @Transactional(propagation = Propagation.REQUIRES_NEW)
    public void auditLog(String event) {
        AuditLog log = new AuditLog();
        log.setEvent(event);
        auditLogRepository.save(log);
    }
}
```

Then update `PaymentService.java` to inject and use `AuditService`:

```java
package com.dojo.tx;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Transactional;

@Service
public class PaymentService {

    @Autowired
    private PaymentRepository paymentRepository;

    @Autowired
    private AuditService auditService;  // inject the new service

    @Transactional
    public void processPayment(String description) {
        Payment payment = new Payment();
        payment.setDescription(description);
        paymentRepository.save(payment);

        // Now goes through the Spring proxy for AuditService
        // REQUIRES_NEW creates a new transaction and commits it independently
        auditService.auditLog("Payment attempted: " + description);

        if (description.contains("FAIL")) {
            throw new RuntimeException("Simulated payment failure — outer TX rolls back");
        }
    }
}
```

You can also remove the `auditLog` method from `PaymentService` entirely — it no longer belongs there.

## Option B: Self-inject with `@Lazy`

If restructuring is not possible, inject the bean itself:

```java
@Service
public class PaymentService {

    @Autowired
    private PaymentRepository paymentRepository;

    @Autowired
    private AuditLogRepository auditLogRepository;

    // Self-injection: @Lazy breaks the circular dependency
    @Autowired
    @Lazy
    private PaymentService self;

    @Transactional
    public void processPayment(String description) {
        Payment payment = new Payment();
        payment.setDescription(description);
        paymentRepository.save(payment);

        // Goes through the proxy now — REQUIRES_NEW works
        self.auditLog("Payment attempted: " + description);

        if (description.contains("FAIL")) {
            throw new RuntimeException("Simulated payment failure — outer TX rolls back");
        }
    }

    @Transactional(propagation = org.springframework.transaction.annotation.Propagation.REQUIRES_NEW)
    public void auditLog(String event) {
        AuditLog log = new AuditLog();
        log.setEvent(event);
        auditLogRepository.save(log);
    }
}
```

## Why Option A is preferred

Self-injection (`self`) is a code smell — it signals the class has too many responsibilities. `AuditService` is a natural cohesion boundary: audit logging is a cross-cutting concern that belongs in its own bean. It is also independently testable. Option B is acceptable for legacy code where restructuring is risky, but for new code Option A is always cleaner.

## Why REQUIRES_NEW is needed

`Propagation.REQUIRES_NEW` suspends the current transaction, opens a new one, commits it, then resumes the original. This means the audit log commit is atomic and independent — a failure in the outer transaction (payment failure) does not affect the audit log's transaction.

Without `REQUIRES_NEW`, `auditLog` joins the outer transaction (default `REQUIRED` propagation). Both saves are in the same ACID unit — both commit or both roll back together.
