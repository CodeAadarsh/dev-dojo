# Build, Containers, and Cloud Foundry

SAP BTP runs thousands of Spring Boot services across Cloud Foundry and Kubernetes; a 450 MB fat JAR deployed to CF costs 45 seconds of push time and 450 MB of memory baseline — a layered JAR combined with a jlink custom JRE cuts this to 180 MB and starts 2× faster. This module covers every step from `mvn package` to a production-grade container and CF/K8s deployment, including the SAP-specific Cloud Foundry context your team ships to daily.

---

## 1. Maven vs Gradle

**Maven** is the default in Spring Initializr and the dominant choice in enterprises. Its strengths:

- Convention-over-config: `src/main/java`, `src/main/resources`, `src/test/java` are fixed — no config needed.
- Predictable lifecycle: `validate → compile → test → package → verify → install → deploy`. Every CI pipeline understands it.
- Spring Boot parent POM (`spring-boot-starter-parent`) manages all dependency versions and plugin config in one inheritance line.
- Tooling support: IDEs, SAP's internal Jenkins pipelines, and CF buildpacks all understand Maven out of the box.

```xml
<parent>
  <groupId>org.springframework.boot</groupId>
  <artifactId>spring-boot-starter-parent</artifactId>
  <version>3.2.0</version>
</parent>
```

**Gradle** dominates in large multi-module monorepos (Android, large Google/Meta internal projects) for different reasons:

- **Incremental builds**: only tasks whose inputs changed are re-executed — a 200-module monorepo where you changed one file rebuilds one module.
- **Build cache**: task outputs are cached by input hash. CI re-uses cached outputs across branches.
- **Configuration cache**: the configuration phase itself is cached, skipping Groovy/Kotlin DSL evaluation on subsequent runs.
- Kotlin DSL (`.kts`) gives IDE autocomplete for build files.

**When to use which:**

| Situation | Recommendation |
|-----------|---------------|
| New Spring Boot microservice | Maven — zero friction |
| SAP internal service (PP3, AI Core) | Maven — matches team tooling |
| Android + backend in one repo | Gradle |
| 50+ module monorepo with shared libs | Gradle — incremental builds save CI minutes |
| Team owns multiple languages | Gradle — polyglot build |

---

## 2. Spring Boot Layered JAR

The default Spring Boot fat JAR bundles all dependencies into one archive. Every single-line code change produces a 150 MB upload to your Docker registry, busting the layer cache for the entire JAR.

**Layered JARs** split the fat JAR into four layers ordered by change frequency:

| Layer | Contents | Change frequency |
|-------|----------|-----------------|
| `dependencies` | Third-party JARs (from Maven Central) | Months |
| `spring-boot-loader` | Spring Boot loader classes | Per Spring Boot upgrade |
| `snapshot-dependencies` | `-SNAPSHOT` JARs (internal libs) | Days |
| `application` | Your compiled classes + resources | Every commit |

Enable layers in `pom.xml`:

```xml
<plugin>
  <groupId>org.springframework.boot</groupId>
  <artifactId>spring-boot-maven-plugin</artifactId>
  <configuration>
    <layers>
      <enabled>true</enabled>
    </layers>
  </configuration>
</plugin>
```

Inspect and extract layers:

```bash
# List layers and their contents
java -Djarmode=layertools -jar target/app.jar list

# Extract all layers into subdirectories
java -Djarmode=layertools -jar target/app.jar extract --destination extracted/
# Creates: extracted/dependencies/, extracted/spring-boot-loader/,
#          extracted/snapshot-dependencies/, extracted/application/
```

**Why this improves Docker cache:** Docker caches each `COPY` layer independently. If you `COPY dependencies/` first and your `application/` layer last, pushing a code change only invalidates the `application/` layer — the 140 MB `dependencies/` layer is served from cache. Without layered JARs, every change invalidates the single fat JAR layer.

---

## 3. Buildpacks

Cloud Native Buildpacks produce OCI images from source code without a Dockerfile. Spring Boot's Maven plugin supports them directly:

```bash
# Build an OCI image using Paketo Buildpacks
mvn spring-boot:build-image -Dspring-boot.build-image.imageName=myapp:latest
```

Useful environment variable overrides:

| Variable | Purpose |
|----------|---------|
| `BP_JVM_VERSION=21` | Select Java 21 JDK in the buildpack |
| `BPL_JVM_THREAD_COUNT=50` | Set JVM thread count hint (affects memory calculator) |
| `BPL_JVM_HEAD_ROOM=10` | Reserve 10% of container memory for non-heap |
| `BP_SPRING_CLOUD_BINDINGS_DISABLED=true` | Disable service binding auto-config |

**Cloud Foundry and buildpacks:** CF has used buildpacks since v1. `cf push` automatically detects the Java buildpack and builds an OCI-compatible droplet. You get the same layer-caching benefits by using the layered JAR approach even in CF — the Java buildpack supports it.

---

## 4. jlink Custom JRE

A full JDK is ~350 MB. A JRE is ~180 MB. A custom JRE with `jlink` containing only the modules your app uses can be 50–80 MB.

**Step 1 — find required modules:**

```bash
# After mvn package, find module dependencies of the fat JAR and all its libs
jdeps --print-module-deps \
      --class-path 'BOOT-INF/lib/*' \
      --multi-release 21 \
      target/app.jar 2>/dev/null
# Output: java.base,java.logging,java.management,java.naming,java.net.http,java.sql,java.xml
```

**Step 2 — build custom JRE:**

```bash
jlink \
  --module-path $JAVA_HOME/jmods \
  --add-modules java.base,java.logging,java.management,java.naming,java.net.http,java.sql,java.xml \
  --strip-debug \
  --no-man-pages \
  --no-header-files \
  --compress=2 \
  --output custom-jre
# Result: custom-jre/ directory, ~65 MB
```

**Common modules for Spring Boot:**

```
java.base,java.compiler,java.instrument,java.logging,java.management,
java.management.rmi,java.naming,java.net.http,java.rmi,java.scripting,
java.security.jgss,java.security.sasl,java.sql,java.xml,
jdk.attach,jdk.jfr,jdk.management,jdk.unsupported
```

> Spring Boot's auto-configuration touches many modules. When in doubt, start with the full list from `jdeps` and trim iteratively.

---

## 5. Distroless Multi-Stage Dockerfile

**Code Snippet 1 — Layered JAR + JRE-only runtime image:**

```dockerfile
# ── Stage 1: Build ────────────────────────────────────────────────────────────
FROM eclipse-temurin:21-jdk-alpine AS builder
WORKDIR /app

# Cache dependency downloads separately from application code
COPY pom.xml .
COPY .mvn/ .mvn/
COPY mvnw .
RUN ./mvnw -q dependency:go-offline

COPY src ./src
RUN ./mvnw -q package -DskipTests

# Extract layered JAR into separate directories
RUN java -Djarmode=layertools -jar target/*.jar extract --destination /app/extracted

# ── Stage 2: Runtime ──────────────────────────────────────────────────────────
# eclipse-temurin:21-jre-alpine is ~230 MB vs JDK ~460 MB
FROM eclipse-temurin:21-jre-alpine
WORKDIR /app

# Non-root user — required for most security policies including SAP BTP
RUN addgroup -S spring && adduser -S spring -G spring
USER spring:spring

# COPY in layer order: least-changed first → best Docker cache hit rate
COPY --from=builder /app/extracted/dependencies/ ./
COPY --from=builder /app/extracted/spring-boot-loader/ ./
COPY --from=builder /app/extracted/snapshot-dependencies/ ./
COPY --from=builder /app/extracted/application/ ./

# JarLauncher understands the layered structure — not java -jar
ENTRYPOINT ["java", \
  "-XX:+UseContainerSupport", \
  "-XX:MaxRAMPercentage=75.0", \
  "-XX:+UseZGC", \
  "org.springframework.boot.loader.launch.JarLauncher"]

EXPOSE 8080
```

**Why `JarLauncher` not `java -jar`:** when you extract layers, there is no fat JAR to run with `-jar`. `JarLauncher` reconstructs the classpath from the extracted directories.

**Distroless option:** replace the runtime stage base with `gcr.io/distroless/java21-debian12`. Distroless contains only the JRE and glibc — no shell, no package manager, no curl. This eliminates ~80% of CVEs that come from base OS packages. The tradeoff: you cannot `kubectl exec` into the container for debugging. Use ephemeral debug containers (`kubectl debug`) instead.

---

## 6. Cloud Foundry Deployment

**Code Snippet 2 — CF manifest and K8s Deployment:**

```yaml
# manifest.yml — read by `cf push`
---
applications:
  - name: payment-service
    memory: 512M
    disk_quota: 1G
    instances: 2
    buildpacks:
      - java_buildpack
    path: target/payment-service.jar
    health-check-type: http
    health-check-http-endpoint: /actuator/health
    timeout: 90
    env:
      SPRING_PROFILES_ACTIVE: production
      JBP_CONFIG_OPEN_JDK_JRE: '{ jre: { version: 21.+ } }'
      JAVA_OPTS: >-
        -XX:+UseContainerSupport
        -XX:MaxRAMPercentage=70.0
        -XX:+UseZGC
      # server.port picks up $PORT injected by CF router
      SERVER_PORT: 8080
```

```bash
# Deploy
cf push

# Set a secret without putting it in manifest (no git leak)
cf set-env payment-service DB_PASSWORD "s3cr3t"
cf restage payment-service

# Blue-green zero-downtime deploy
cf push payment-service-green -n payment-green
cf map-route payment-service-green apps.internal --hostname payment
cf unmap-route payment-service apps.internal --hostname payment
cf delete payment-service -f
cf rename payment-service-green payment-service
```

**`$PORT` binding:** CF injects the port as the `PORT` environment variable. Spring Boot picks it up automatically via `server.port=${PORT:8080}` — set this in `application.properties` or rely on the default (Spring Boot 3.x reads `PORT` automatically via CF-specific auto-configuration from `spring-cloud-connectors`).

**SAP context:** SAP BTP CF uses the standard Cloud Foundry API. VCAP_SERVICES is auto-parsed by Spring Cloud Connectors or the SAP Java Buildpack extension. The `spring-cloud-starter-cloudfoundry-connectors` or SAP's `java-buildpack-auto-reconfiguration` can wire datasource, Redis, and RabbitMQ from service bindings automatically.

---

## 7. Kubernetes Deployment

```yaml
# k8s/deployment.yaml
apiVersion: apps/v1
kind: Deployment
metadata:
  name: payment-service
  namespace: production
spec:
  replicas: 3
  selector:
    matchLabels:
      app: payment-service
  template:
    metadata:
      labels:
        app: payment-service
    spec:
      topologySpreadConstraints:
        - maxSkew: 1
          topologyKey: topology.kubernetes.io/zone
          whenUnsatisfiable: DoNotSchedule
          labelSelector:
            matchLabels:
              app: payment-service
      containers:
        - name: payment-service
          image: registry.example.com/payment-service:1.2.3
          ports:
            - containerPort: 8080
          env:
            - name: SPRING_PROFILES_ACTIVE
              value: production
          resources:
            requests:
              cpu: "500m"
              memory: "512Mi"
            limits:
              cpu: "2000m"
              memory: "1Gi"
          # startupProbe: gives the app time to start before liveness kicks in
          # failureThreshold * periodSeconds = 30 * 10 = 5 minutes startup budget
          startupProbe:
            httpGet:
              path: /actuator/health/liveness
              port: 8080
            failureThreshold: 30
            periodSeconds: 10
          # livenessProbe: restart the pod if deadlocked
          livenessProbe:
            httpGet:
              path: /actuator/health/liveness
              port: 8080
            initialDelaySeconds: 0
            periodSeconds: 10
            failureThreshold: 3
          # readinessProbe: remove from Service endpoints if not ready
          readinessProbe:
            httpGet:
              path: /actuator/health/readiness
              port: 8080
            initialDelaySeconds: 0
            periodSeconds: 5
            failureThreshold: 3
```

**Probe strategy:**

- `startupProbe` runs first, using `liveness` endpoint. Until it succeeds, `livenessProbe` is suppressed. This prevents Kubernetes from killing a legitimately slow-starting app.
- `livenessProbe` signals "I am deadlocked or corrupted — restart me." Use the `/liveness` actuator which checks application-layer health only.
- `readinessProbe` signals "I am ready to receive traffic." Use the `/readiness` actuator which includes downstream dependency checks (database reachable, etc.).

**Resource sizing rule of thumb for Spring Boot on K8s:**

```
memory limit  = -Xmx + metaspace (~150 MB) + direct buffers (~100 MB) + overhead (~150 MB)
              = heap + ~400 MB
cpu request   = p99 CPU usage under steady load (profile with async-profiler first)
cpu limit     = 2–4× cpu request (burst capacity; don't throttle aggressively)
```

Set `-XX:MaxRAMPercentage=75.0` and let the JVM compute `-Xmx` from the cgroup memory limit — do not hardcode `-Xms`/`-Xmx` in containers unless you need sub-100 MB precision.

---

## Debugging

| Symptom | Cause | Fix |
|---------|-------|-----|
| `ClassNotFoundException: com.sun.management.HotSpotDiagnosticMXBean` after jlink | Required JDK module not included | Add `jdk.management` to `--add-modules` in jlink command |
| CF push: app crashes immediately with exit code 137 | OOM at start — JVM heap exceeds CF memory quota | Increase `memory:` in manifest or set `JAVA_OPTS: -XX:MaxRAMPercentage=60.0` |
| K8s liveness probe kills pod every 60s | No `startupProbe`; liveness fires during class loading | Add `startupProbe` with `failureThreshold=30, periodSeconds=10` |
| Docker layer cache busted on every push even without code change | `COPY src ./src` appears before `COPY pom.xml` | Copy `pom.xml` and `mvnw` first, run `dependency:go-offline`, then copy `src` |
| `JarLauncher` class not found in extracted layers | Extracted directory structure wrong | Confirm `java -Djarmode=layertools -jar app.jar list` output matches COPY paths |
| `missing required module: java.sql` from Hibernate | jdeps misses dynamic reflection-based module loading | Start with the full `jdeps` output + add `java.sql,java.naming` manually |

---

## Checkpoint

1. What is the correct order of layers in a Spring Boot layered JAR, from least-changed to most-changed? Why does this order matter for Docker build cache?

   **Answer:** `dependencies → spring-boot-loader → snapshot-dependencies → application`. Least-changed layers appear in earlier `COPY` instructions — a change to `application` only invalidates that one layer, not the 140 MB `dependencies` layer.

2. What command extracts layered JAR contents into directories? What JVM argument triggers the extraction mode?

   **Answer:** `java -Djarmode=layertools -jar app.jar extract --destination /app/extracted`. The `-Djarmode=layertools` argument activates the layer tools mode embedded in the fat JAR by the Spring Boot plugin.

3. After extracting a layered JAR, why do you use `org.springframework.boot.loader.launch.JarLauncher` as the ENTRYPOINT instead of `java -jar`?

   **Answer:** There is no fat JAR to pass to `-jar` after extraction. `JarLauncher` reconstructs the classpath from the extracted layer directories.

4. What two things does `jdeps --print-module-deps` tell you, and why is its output necessary for jlink?

   **Answer:** It prints all Java module dependencies of the JAR and its classpath. jlink needs an explicit `--add-modules` list — it cannot discover dependencies automatically; without this list you either include everything (no size benefit) or miss modules (runtime errors).

5. What is the difference between `health-check-type: http` and the default `health-check-type: port` in a CF manifest?

   **Answer:** `port` just checks that a TCP port is accepting connections. `http` makes an actual HTTP GET request to `health-check-http-endpoint` and requires a 200 response — it verifies the application is functionally ready, not just listening.

6. What environment variable does CF inject for the port, and how does Spring Boot consume it?

   **Answer:** CF injects `PORT`. Spring Boot reads it via `server.port=${PORT:8080}` in `application.properties`, or via the CF auto-reconfiguration mechanism which sets the port automatically.

7. Explain the three K8s probes (`startupProbe`, `livenessProbe`, `readinessProbe`) and what happens if each fails.

   **Answer:** `startupProbe` failure during startup prevents `livenessProbe` from firing and eventually kills the pod with `StartError`. `livenessProbe` failure after startup triggers a pod restart. `readinessProbe` failure removes the pod from the Service's endpoint list, stopping traffic, without restarting the pod.

8. What is the formula for computing the K8s memory limit for a Spring Boot app given a known `-Xmx`?

   **Answer:** `memory limit ≈ -Xmx + 400 MB` (covering metaspace ~150 MB, direct buffers ~100 MB, JVM overhead ~150 MB). Set `-XX:MaxRAMPercentage=75.0` to let the JVM derive its own `-Xmx` from the cgroup limit instead of hardcoding.

---

➡ You have completed the **Java/Spring Boot at Scale** module sequence. The challenges ahead ask you to apply every concept hands-on: fixing N+1 queries, adding WebFlux backpressure, debugging transactional self-invocation, sizing circuit breakers, profiling GC, computing HikariCP pool sizes, shrinking container images, and wiring end-to-end observability.
