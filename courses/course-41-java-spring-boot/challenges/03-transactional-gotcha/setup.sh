#!/usr/bin/env bash
# Plants the @Transactional self-invocation starter project.
# Idempotent — re-running regenerates source files.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/03-transactional-gotcha"
mkdir -p "$WORK/src/main/java/com/dojo/tx"
mkdir -p "$WORK/src/main/resources"
mkdir -p "$WORK/src/test/java/com/dojo/tx"

# ── pom.xml ───────────────────────────────────────────────────────────────────
cat > "$WORK/pom.xml" << 'POMEOF'
<?xml version="1.0" encoding="UTF-8"?>
<project xmlns="http://maven.apache.org/POM/4.0.0"
         xmlns:xsi="http://www.w3.org/2001/XMLSchema-instance"
         xsi:schemaLocation="http://maven.apache.org/POM/4.0.0 https://maven.apache.org/xsd/maven-4.0.0.xsd">
  <modelVersion>4.0.0</modelVersion>
  <parent>
    <groupId>org.springframework.boot</groupId>
    <artifactId>spring-boot-starter-parent</artifactId>
    <version>3.2.0</version>
  </parent>
  <groupId>com.dojo</groupId>
  <artifactId>transactional-gotcha</artifactId>
  <version>0.0.1-SNAPSHOT</version>
  <properties>
    <java.version>21</java.version>
  </properties>
  <dependencies>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-data-jpa</artifactId>
    </dependency>
    <dependency>
      <groupId>com.h2database</groupId>
      <artifactId>h2</artifactId>
      <scope>runtime</scope>
    </dependency>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-test</artifactId>
      <scope>test</scope>
    </dependency>
  </dependencies>
  <build>
    <plugins>
      <plugin>
        <groupId>org.springframework.boot</groupId>
        <artifactId>spring-boot-maven-plugin</artifactId>
      </plugin>
    </plugins>
  </build>
</project>
POMEOF

# ── TxApplication.java ────────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/tx/TxApplication.java" << 'JAVAEOF'
package com.dojo.tx;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class TxApplication {
    public static void main(String[] args) {
        SpringApplication.run(TxApplication.class, args);
    }
}
JAVAEOF

# ── Payment.java ──────────────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/tx/Payment.java" << 'JAVAEOF'
package com.dojo.tx;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.CreationTimestamp;
import java.time.Instant;

@Entity
@Table(name = "payments")
public class Payment {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private String description;

    @CreationTimestamp
    private Instant createdAt;

    public Long getId() { return id; }
    public void setId(Long id) { this.id = id; }
    public String getDescription() { return description; }
    public void setDescription(String description) { this.description = description; }
    public Instant getCreatedAt() { return createdAt; }
}
JAVAEOF

# ── AuditLog.java ─────────────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/tx/AuditLog.java" << 'JAVAEOF'
package com.dojo.tx;

import jakarta.persistence.Column;
import jakarta.persistence.Entity;
import jakarta.persistence.GeneratedValue;
import jakarta.persistence.GenerationType;
import jakarta.persistence.Id;
import jakarta.persistence.Table;
import org.hibernate.annotations.CreationTimestamp;
import java.time.Instant;

@Entity
@Table(name = "audit_logs")
public class AuditLog {

    @Id
    @GeneratedValue(strategy = GenerationType.IDENTITY)
    private Long id;

    @Column(nullable = false)
    private String event;

    @CreationTimestamp
    private Instant createdAt;

    public Long getId() { return id; }
    public void setId(Long id) { this.id = id; }
    public String getEvent() { return event; }
    public void setEvent(String event) { this.event = event; }
    public Instant getCreatedAt() { return createdAt; }
}
JAVAEOF

# ── PaymentRepository.java ────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/tx/PaymentRepository.java" << 'JAVAEOF'
package com.dojo.tx;

import org.springframework.data.jpa.repository.JpaRepository;

public interface PaymentRepository extends JpaRepository<Payment, Long> {
}
JAVAEOF

# ── AuditLogRepository.java ───────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/tx/AuditLogRepository.java" << 'JAVAEOF'
package com.dojo.tx;

import org.springframework.data.jpa.repository.JpaRepository;

public interface AuditLogRepository extends JpaRepository<AuditLog, Long> {
}
JAVAEOF

# ── PaymentService.java — contains the self-invocation bug ───────────────────
cat > "$WORK/src/main/java/com/dojo/tx/PaymentService.java" << 'JAVAEOF'
package com.dojo.tx;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.stereotype.Service;
import org.springframework.transaction.annotation.Propagation;
import org.springframework.transaction.annotation.Transactional;

@Service
public class PaymentService {

    @Autowired
    private PaymentRepository paymentRepository;

    @Autowired
    private AuditLogRepository auditLogRepository;

    /**
     * BUG: calls this.auditLog() directly — bypasses the Spring proxy.
     * @Transactional(REQUIRES_NEW) on auditLog has NO effect here.
     * When this method throws, BOTH payment and auditLog roll back.
     *
     * YOUR CODE HERE: fix the self-invocation so auditLog runs in its
     * own independent transaction (committed even when this method fails).
     *
     * Hint: extract AuditService as a separate @Service bean, inject it,
     * and call auditService.auditLog(...) instead of this.auditLog(...).
     */
    @Transactional
    public void processPayment(String description) {
        Payment payment = new Payment();
        payment.setDescription(description);
        paymentRepository.save(payment);

        // BUG: self-invocation bypasses the proxy
        this.auditLog("Payment attempted: " + description);

        if (description.contains("FAIL")) {
            throw new RuntimeException("Simulated payment failure — outer TX rolls back");
        }
    }

    /**
     * Intended to run in its own independent transaction (REQUIRES_NEW).
     * Currently broken due to self-invocation — joins the outer transaction instead.
     */
    @Transactional(propagation = Propagation.REQUIRES_NEW)
    public void auditLog(String event) {
        AuditLog log = new AuditLog();
        log.setEvent(event);
        auditLogRepository.save(log);
    }
}
JAVAEOF

# ── application.properties ────────────────────────────────────────────────────
cat > "$WORK/src/main/resources/application.properties" << 'PROPEOF'
spring.datasource.url=jdbc:h2:mem:testdb;DB_CLOSE_DELAY=-1
spring.datasource.driver-class-name=org.h2.Driver
spring.jpa.hibernate.ddl-auto=create-drop
spring.jpa.show-sql=false
PROPEOF

# ── SampleTest.java ───────────────────────────────────────────────────────────
cat > "$WORK/src/test/java/com/dojo/tx/SampleTest.java" << 'JAVAEOF'
package com.dojo.tx;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.transaction.annotation.Transactional;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Visible sample showing the bug in action.
 * Run this to see that audit logs disappear when processPayment throws.
 * After your fix, this test should FAIL (proving the bug existed)
 * — the verifier tests prove the fix works.
 */
@SpringBootTest
class SampleTest {

    @Autowired
    private PaymentService paymentService;

    @Autowired
    private AuditLogRepository auditLogRepository;

    @Autowired
    private PaymentRepository paymentRepository;

    @Test
    void audit_log_disappears_with_bug() {
        // This test demonstrates the bug: even though REQUIRES_NEW was intended,
        // self-invocation means the audit log rolls back with the payment.
        try {
            paymentService.processPayment("FAIL_demo");
        } catch (RuntimeException ignored) {
            // expected
        }

        long auditCount = auditLogRepository.count();
        long paymentCount = paymentRepository.count();

        System.out.println("After FAIL: payments=" + paymentCount + ", auditLogs=" + auditCount);
        System.out.println("BUG present if auditLogs == 0 (both rolled back together)");
        System.out.println("BUG fixed  if auditLogs == 1 (audit log survived independently)");

        // This assertion PASSES with the bug (both are 0).
        // After your fix, auditCount will be 1 — this assertion will FAIL here
        // but the verifier VerifyTxTest will PASS.
        // This sample test is intentionally written to show the buggy state.
        assertEquals(0, auditCount, "With bug: audit log rolled back — count should be 0");
    }
}
JAVAEOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : fix PaymentService so that auditLog() runs in its own"
echo "                 independent transaction (REQUIRES_NEW) even when"
echo "                 processPayment() throws and rolls back."
echo
echo "The bug        : this.auditLog() bypasses the Spring proxy."
echo "The fix        : extract AuditService as a separate @Service bean."
echo
echo "Prerequisites  :"
echo "  cd $WORK && mvn -q dependency:go-offline"
echo
echo "Run sample test: cd $WORK && mvn -q test -Dtest=SampleTest"
echo "Verify + flag  : bash courses/course-41-java-spring-boot/challenges/03-transactional-gotcha/verify.sh"
