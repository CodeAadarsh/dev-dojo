# Build a Lean Container Image

A deploy ticket from the SAP BTP platform team: *"The spring-payments service image is 428MB. With 60 replicas, pulling it on a cold node takes 45 seconds and blocks pod scheduling. We need images under 180MB. The JDK alone is 220MB we don't need at runtime."*

The root cause: the standard Dockerfile copies the fat JAR into an `eclipse-temurin:21-jdk` base. The JDK compiler, debugger, and development tools ship to production. None of them run in production.

## Context

`setup.sh` plants a Spring Boot app:

```
~/.kube-dojo-work/course-41/07-build-a-lean-image/
├── pom.xml              (spring-boot-maven-plugin with layers enabled)
├── src/main/java/com/dojo/lean/
│   ├── LeanApplication.java
│   └── HealthController.java  (GET /health → {"status":"UP"})
├── src/main/resources/application.properties
├── Dockerfile.starter   (single-stage, JDK + fat JAR = ~420MB — reference only)
└── Dockerfile           (stub — your mission)
```

The layered JAR plugin is already configured in pom.xml. After `mvn package`, the JAR knows its own layer structure.

## Mission

Implement a **multi-stage Dockerfile** in `Dockerfile`:

**Stage 1 (builder):** Use `eclipse-temurin:21-jdk-alpine`. Build the JAR, then extract layers:

```bash
java -Djarmode=layertools -jar target/*.jar extract --destination /extracted
```

This produces four directories under `/extracted`:

| Directory | Contents | Changes how often? |
|-----------|----------|-------------------|
| `dependencies/` | Third-party JARs | Rarely — only on dep upgrades |
| `spring-boot-loader/` | Spring Boot loader classes | Rarely |
| `snapshot-dependencies/` | SNAPSHOT JARs | Occasionally |
| `application/` | Your compiled code | Every build |

**Stage 2 (runtime):** Use `eclipse-temurin:21-jre-alpine` (JRE, not JDK). Copy each layer directory separately — Docker caches each `COPY` layer independently, so a code-only change reuses the `dependencies` and `spring-boot-loader` cache layers.

Final entrypoint: `java org.springframework.boot.loader.launch.JarLauncher`

## Verify checks

The verifier runs these checks in order:

1. `mvn package -DskipTests` builds successfully
2. `docker build -t dojo-lean-verify -f Dockerfile .` succeeds
3. Image size ≤ **180MB** (checked via `docker inspect --format '{{.Size}}'`)
4. Container starts on port 8099
5. `GET http://localhost:8099/health` returns a body containing `"UP"`

## Why it matters

| Image | Size | Pull time (100Mbps) | Cold-start memory |
|-------|------|--------------------|--------------------|
| eclipse-temurin:21-jdk + fat JAR | ~428MB | ~34s | +428MB per replica |
| eclipse-temurin:21-jre-alpine + layered | ~160MB | ~13s | +160MB per replica |

For 60 replicas: 428MB × 60 = 25.7GB vs 160MB × 60 = 9.6GB of image layer storage.

## Run it

```bash
# First build the JAR
cd ~/.kube-dojo-work/course-41/07-build-a-lean-image
mvn package -DskipTests

# Then verify
bash courses/course-41-java-spring-boot/challenges/07-build-a-lean-image/verify.sh
```
