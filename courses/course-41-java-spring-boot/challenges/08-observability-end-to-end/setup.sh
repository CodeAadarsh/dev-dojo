#!/usr/bin/env bash
# Plants the observability starter project for challenge 08-observability-end-to-end.
# Idempotent — re-running regenerates source files.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/08-observability-end-to-end"
mkdir -p "$WORK/src/main/java/com/dojo/obs"
mkdir -p "$WORK/src/main/resources"
mkdir -p "$WORK/src/test/java/com/dojo/obs"

# ── pom.xml — no micrometer-registry-prometheus yet ──────────────────────────
cat > "$WORK/pom.xml" << 'EOF'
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
  <artifactId>observability-end-to-end</artifactId>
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
      <artifactId>spring-boot-starter-actuator</artifactId>
    </dependency>
    <!-- YOUR CODE HERE: add micrometer-registry-prometheus dependency -->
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
EOF

# ── ObsApplication.java ───────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/obs/ObsApplication.java" << 'EOF'
package com.dojo.obs;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class ObsApplication {
    public static void main(String[] args) {
        SpringApplication.run(ObsApplication.class, args);
    }
}
EOF

# ── OrderController.java — stub without MeterRegistry ────────────────────────
cat > "$WORK/src/main/java/com/dojo/obs/OrderController.java" << 'EOF'
package com.dojo.obs;

import org.springframework.http.HttpStatus;
import org.springframework.http.ResponseEntity;
import org.springframework.web.bind.annotation.PostMapping;
import org.springframework.web.bind.annotation.RequestBody;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;
import java.util.Map;

@RestController
@RequestMapping("/orders")
public class OrderController {

    // YOUR CODE HERE: inject MeterRegistry via constructor and create a Counter:
    //   Counter.builder("orders_created_total")
    //          .tag("status", "success")
    //          .description("Total orders created successfully")
    //          .register(meterRegistry)

    @PostMapping
    public ResponseEntity<Map<String, String>> createOrder(@RequestBody Map<String, String> body) {
        // YOUR CODE HERE: increment the counter before returning
        return ResponseEntity.status(HttpStatus.CREATED)
            .body(Map.of("id", "order-123", "status", "created"));
    }
}
EOF

# ── application.properties — no management config yet ────────────────────────
cat > "$WORK/src/main/resources/application.properties" << 'EOF'
# YOUR CODE HERE: expose the prometheus actuator endpoint
# management.endpoints.web.exposure.include=...

# YOUR CODE HERE: enable percentile histograms for HTTP request metrics
# management.metrics.distribution.percentiles-histogram.http.server.requests=...
EOF

echo
echo "Work directory : $WORK"
echo
echo "Task           : three changes required:"
echo "  1. Add micrometer-registry-prometheus dependency to pom.xml"
echo "  2. Configure management endpoints in application.properties"
echo "  3. Add a Counter named 'orders_created_total' in OrderController"
echo
echo "Verify         : bash courses/course-41-java-spring-boot/challenges/08-observability-end-to-end/verify.sh"
