#!/usr/bin/env bash
# Plants the WebFlux backpressure starter project.
# Idempotent — re-running regenerates source files.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/02-webflux-backpressure"
mkdir -p "$WORK/src/main/java/com/dojo/stream"
mkdir -p "$WORK/src/test/java/com/dojo/stream"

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
  <artifactId>webflux-backpressure</artifactId>
  <version>0.0.1-SNAPSHOT</version>
  <properties>
    <java.version>21</java.version>
  </properties>
  <dependencies>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-webflux</artifactId>
    </dependency>
    <dependency>
      <groupId>io.projectreactor</groupId>
      <artifactId>reactor-test</artifactId>
      <scope>test</scope>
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

# ── StreamApplication.java ────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/stream/StreamApplication.java" << 'JAVAEOF'
package com.dojo.stream;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class StreamApplication {
    public static void main(String[] args) {
        SpringApplication.run(StreamApplication.class, args);
    }
}
JAVAEOF

# ── EventController.java — no backpressure (learner adds it) ──────────────────
cat > "$WORK/src/main/java/com/dojo/stream/EventController.java" << 'JAVAEOF'
package com.dojo.stream;

import org.springframework.http.MediaType;
import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import reactor.core.publisher.Flux;

@RestController
public class EventController {

    /**
     * Returns 10,000 events with no demand control.
     *
     * YOUR CODE HERE: add .limitRate(100) or .onBackpressureBuffer(500)
     * so a slow subscriber receives items in bounded batches rather than
     * all 10,000 being produced and queued regardless of demand.
     */
    @GetMapping(value = "/events", produces = MediaType.TEXT_EVENT_STREAM_VALUE)
    public Flux<String> events() {
        return Flux.range(1, 10_000)
                   .map(i -> "event-" + i);
        // No backpressure — a slow subscriber will cause unbounded buffering
    }
}
JAVAEOF

# ── SampleTest.java ───────────────────────────────────────────────────────────
cat > "$WORK/src/test/java/com/dojo/stream/SampleTest.java" << 'JAVAEOF'
package com.dojo.stream;

import org.junit.jupiter.api.Test;
import reactor.core.publisher.Flux;
import reactor.test.StepVerifier;

/**
 * Visible sanity test — run this to understand the current unbounded behavior.
 * This test passes even without backpressure because StepVerifier requests
 * Long.MAX_VALUE by default (unbounded demand). The verifier uses bounded demand.
 */
class SampleTest {

    @Test
    void events_emits_10000_elements() {
        EventController controller = new EventController();
        StepVerifier.create(controller.events())
                    .expectNextCount(10_000)
                    .verifyComplete();
    }

    @Test
    void take_100_works_even_without_backpressure() {
        EventController controller = new EventController();
        // This passes even without limitRate — take() cancels after 100
        StepVerifier.create(controller.events().take(100))
                    .expectNextCount(100)
                    .verifyComplete();
    }
}
JAVAEOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : add backpressure to EventController.events()"
echo "                 so the verify.sh bounded-demand test passes."
echo
echo "Hint           : add .limitRate(100) before the return in events()"
echo
echo "Prerequisites  :"
echo "  cd $WORK && mvn -q dependency:go-offline"
echo
echo "Run sample test: cd $WORK && mvn -q test -Dtest=SampleTest"
echo "Verify + flag  : bash courses/course-41-java-spring-boot/challenges/02-webflux-backpressure/verify.sh"
