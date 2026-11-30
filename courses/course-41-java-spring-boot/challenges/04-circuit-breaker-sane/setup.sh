#!/usr/bin/env bash
# Plants the circuit breaker starter project.
# Idempotent — re-running regenerates source files.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/04-circuit-breaker-sane"
mkdir -p "$WORK/src/main/java/com/dojo/cb"
mkdir -p "$WORK/src/main/resources"
mkdir -p "$WORK/src/test/java/com/dojo/cb"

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
  <artifactId>circuit-breaker-sane</artifactId>
  <version>0.0.1-SNAPSHOT</version>
  <properties>
    <java.version>21</java.version>
  </properties>
  <dependencies>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-web</artifactId>
    </dependency>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-aop</artifactId>
    </dependency>
    <dependency>
      <groupId>io.github.resilience4j</groupId>
      <artifactId>resilience4j-spring-boot3</artifactId>
      <version>2.1.0</version>
    </dependency>
    <dependency>
      <groupId>io.github.resilience4j</groupId>
      <artifactId>resilience4j-all</artifactId>
      <version>2.1.0</version>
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

# ── CbApplication.java ────────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/cb/CbApplication.java" << 'JAVAEOF'
package com.dojo.cb;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class CbApplication {
    public static void main(String[] args) {
        SpringApplication.run(CbApplication.class, args);
    }
}
JAVAEOF

# ── DownstreamClient.java — do NOT modify ────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/cb/DownstreamClient.java" << 'JAVAEOF'
package com.dojo.cb;

import org.springframework.stereotype.Component;
import java.util.Random;

/**
 * Simulates a flaky downstream service.
 * 60% of calls sleep for 2 seconds then throw an exception.
 * 40% of calls return "OK" immediately.
 * Do NOT modify this class — it represents an uncontrollable third-party dependency.
 */
@Component
public class DownstreamClient {

    private final Random random = new Random();

    public String callDownstream() {
        if (random.nextDouble() < 0.6) {
            try {
                Thread.sleep(2000);
            } catch (InterruptedException e) {
                Thread.currentThread().interrupt();
            }
            throw new RuntimeException("downstream timeout after 2s");
        }
        return "OK";
    }
}
JAVAEOF

# ── PaymentController.java — learner adds @CircuitBreaker + @Bulkhead ────────
cat > "$WORK/src/main/java/com/dojo/cb/PaymentController.java" << 'JAVAEOF'
package com.dojo.cb;

import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;

/**
 * YOUR CODE HERE:
 * 1. Add @CircuitBreaker(name = "downstream", fallbackMethod = "payFallback") to pay()
 * 2. Add @Bulkhead(name = "downstream", type = Bulkhead.Type.SEMAPHORE) to pay()
 * 3. Add a payFallback(Exception e) method returning ResponseEntity<String> with 503
 * 4. Fill in application.yml with Resilience4j config
 *
 * Required imports when you add the annotations:
 *   import io.github.resilience4j.circuitbreaker.annotation.CircuitBreaker;
 *   import io.github.resilience4j.bulkhead.annotation.Bulkhead;
 *   import org.springframework.http.HttpStatus;
 */
@RestController
public class PaymentController {

    @Autowired
    private DownstreamClient downstreamClient;

    @GetMapping("/pay")
    public ResponseEntity<String> pay() {
        String result = downstreamClient.callDownstream();
        return ResponseEntity.ok("Payment processed: " + result);
    }

    // YOUR CODE HERE: add payFallback(Exception e) method
}
JAVAEOF

# ── application.yml ───────────────────────────────────────────────────────────
cat > "$WORK/src/main/resources/application.yml" << 'YAMLEOF'
server:
  port: 8080

resilience4j:
  circuitbreaker:
    instances:
      downstream:
        # YOUR CODE HERE: configure circuit breaker
        # Suggested values:
        #   slidingWindowSize: 10
        #   failureRateThreshold: 50
        #   waitDurationInOpenState: 10s
        #   permittedNumberOfCallsInHalfOpenState: 3
        slidingWindowSize: 10
        failureRateThreshold: 50
        waitDurationInOpenState: 10s
        permittedNumberOfCallsInHalfOpenState: 3
  bulkhead:
    instances:
      downstream:
        # YOUR CODE HERE: configure bulkhead
        # Suggested values:
        #   maxConcurrentCalls: 5
        #   maxWaitDuration: 100ms
        maxConcurrentCalls: 5
        maxWaitDuration: 100ms
YAMLEOF

# ── SampleTest.java ───────────────────────────────────────────────────────────
cat > "$WORK/src/test/java/com/dojo/cb/SampleTest.java" << 'JAVAEOF'
package com.dojo.cb;

import org.junit.jupiter.api.Test;
import org.springframework.beans.factory.annotation.Autowired;
import org.springframework.boot.test.context.SpringBootTest;
import org.springframework.boot.test.web.client.TestRestTemplate;
import org.springframework.boot.test.web.server.LocalServerPort;
import org.springframework.http.ResponseEntity;

import static org.junit.jupiter.api.Assertions.*;

/**
 * Visible sample test — single request to /pay.
 * Before adding @CircuitBreaker, this will sometimes pass (40%) and sometimes
 * block for 2 seconds then fail (60%). After adding the circuit breaker,
 * failures are fast (< 200ms) with HTTP 503.
 */
@SpringBootTest(webEnvironment = SpringBootTest.WebEnvironment.RANDOM_PORT)
class SampleTest {

    @LocalServerPort
    private int port;

    @Autowired
    private TestRestTemplate restTemplate;

    @Test
    void single_request_completes_within_3_seconds() {
        long start = System.currentTimeMillis();
        ResponseEntity<String> response = restTemplate.getForEntity(
            "http://localhost:" + port + "/pay", String.class);
        long elapsed = System.currentTimeMillis() - start;

        System.out.println("Response status: " + response.getStatusCode());
        System.out.println("Elapsed: " + elapsed + "ms");

        // Without circuit breaker: might be 200 OK or fail with 500 after 2s
        // With circuit breaker: will be 200 OK or 503 fast-fail
        assertTrue(response.getStatusCode().is2xxSuccessful() ||
                   response.getStatusCodeValue() == 503,
            "Expected 200 or 503, got: " + response.getStatusCode());
    }
}
JAVAEOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : add @CircuitBreaker + @Bulkhead to PaymentController.pay()"
echo "                 and add payFallback(Exception e) returning 503."
echo "                 The application.yml already has suggested values."
echo
echo "Prerequisites  :"
echo "  cd $WORK && mvn -q dependency:go-offline"
echo
echo "Run sample test: cd $WORK && mvn -q test -Dtest=SampleTest"
echo "Verify + flag  : bash courses/course-41-java-spring-boot/challenges/04-circuit-breaker-sane/verify.sh"
