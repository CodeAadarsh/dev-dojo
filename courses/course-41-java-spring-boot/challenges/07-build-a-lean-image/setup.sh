#!/usr/bin/env bash
# Plants the lean-image starter project for challenge 07-build-a-lean-image.
# Idempotent — re-running regenerates source files.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/07-build-a-lean-image"
mkdir -p "$WORK/src/main/java/com/dojo/lean"
mkdir -p "$WORK/src/main/resources"

# ── pom.xml ───────────────────────────────────────────────────────────────────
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
  <artifactId>lean-image</artifactId>
  <version>0.0.1-SNAPSHOT</version>
  <properties>
    <java.version>21</java.version>
  </properties>
  <dependencies>
    <dependency>
      <groupId>org.springframework.boot</groupId>
      <artifactId>spring-boot-starter-web</artifactId>
    </dependency>
  </dependencies>
  <build>
    <plugins>
      <plugin>
        <groupId>org.springframework.boot</groupId>
        <artifactId>spring-boot-maven-plugin</artifactId>
        <configuration>
          <layers>
            <enabled>true</enabled>
          </layers>
        </configuration>
      </plugin>
    </plugins>
  </build>
</project>
EOF

# ── LeanApplication.java ──────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/lean/LeanApplication.java" << 'EOF'
package com.dojo.lean;

import org.springframework.boot.SpringApplication;
import org.springframework.boot.autoconfigure.SpringBootApplication;

@SpringBootApplication
public class LeanApplication {
    public static void main(String[] args) {
        SpringApplication.run(LeanApplication.class, args);
    }
}
EOF

# ── HealthController.java ─────────────────────────────────────────────────────
cat > "$WORK/src/main/java/com/dojo/lean/HealthController.java" << 'EOF'
package com.dojo.lean;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RestController;
import java.util.Map;

@RestController
public class HealthController {
    @GetMapping("/health")
    public Map<String, String> health() {
        return Map.of("status", "UP");
    }
}
EOF

# ── application.properties ────────────────────────────────────────────────────
cat > "$WORK/src/main/resources/application.properties" << 'EOF'
server.port=8080
EOF

# ── Dockerfile.starter — single-stage reference (DO NOT submit this) ──────────
cat > "$WORK/Dockerfile.starter" << 'EOF'
# Single-stage build — ships the JDK + fat JAR = ~420MB
# This is the BEFORE. Do not use this as your answer.
FROM eclipse-temurin:21-jdk
WORKDIR /app
COPY target/*.jar app.jar
EXPOSE 8080
ENTRYPOINT ["java", "-jar", "app.jar"]
EOF

# ── Dockerfile — stub for learner to implement ────────────────────────────────
# Only create if it does not already exist (preserve learner work on re-run)
if [ ! -f "$WORK/Dockerfile" ]; then
cat > "$WORK/Dockerfile" << 'EOF'
# Stage 1: build the layered JAR and extract its layers
# Base image hint: eclipse-temurin:21-jdk-alpine
# After mvn package, extract layers with:
#   java -Djarmode=layertools -jar target/*.jar extract --destination /extracted
# YOUR CODE HERE

# Stage 2: JRE-only runtime (not JDK — saves ~200MB)
# Base image hint: eclipse-temurin:21-jre-alpine
# COPY the four layer directories from builder in this order:
#   dependencies/, spring-boot-loader/, snapshot-dependencies/, application/
# ENTRYPOINT: ["java", "org.springframework.boot.loader.launch.JarLauncher"]
# YOUR CODE HERE
EOF
fi

echo
echo "Work directory : $WORK"
echo
echo "Task           : implement a multi-stage Dockerfile that produces an image <= 180MB"
echo
echo "Steps          :"
echo "  1. cd $WORK && mvn package -DskipTests"
echo "     (inspect layers: java -Djarmode=layertools -jar target/*.jar list)"
echo "  2. Implement Dockerfile (use Dockerfile.starter as reference for the bad approach)"
echo "  3. Test: docker build -t dojo-lean-test -f Dockerfile . && docker images dojo-lean-test"
echo
echo "Verify         : bash courses/course-41-java-spring-boot/challenges/07-build-a-lean-image/verify.sh"
