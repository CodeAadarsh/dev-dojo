# Solution — Build a Lean Container Image

The key insight: `eclipse-temurin:21-jdk` ships the Java compiler, `javac`, `jshell`, and debugging tools. None of them run in production. `eclipse-temurin:21-jre-alpine` ships only the JVM runtime — the Alpine base reduces the total further.

## Working Dockerfile

```dockerfile
# Stage 1: build the layered JAR and extract its layers
FROM eclipse-temurin:21-jdk-alpine AS builder
WORKDIR /app
COPY pom.xml .
COPY src ./src
RUN mvn -q package -DskipTests
RUN java -Djarmode=layertools -jar target/*.jar extract --destination /extracted

# Stage 2: JRE-only runtime — no JDK compiler tools
FROM eclipse-temurin:21-jre-alpine
WORKDIR /app
# Copy in order of change frequency: rarely-changing first = better cache
COPY --from=builder /extracted/dependencies/ ./
COPY --from=builder /extracted/spring-boot-loader/ ./
COPY --from=builder /extracted/snapshot-dependencies/ ./
COPY --from=builder /extracted/application/ ./
EXPOSE 8080
ENTRYPOINT ["java", "org.springframework.boot.loader.launch.JarLauncher"]
```

## Why each decision matters

**`eclipse-temurin:21-jre-alpine` instead of `eclipse-temurin:21-jdk`**

| Image | Compressed size |
|-------|----------------|
| eclipse-temurin:21-jdk | ~400MB |
| eclipse-temurin:21-jdk-alpine | ~260MB |
| eclipse-temurin:21-jre-alpine | ~90MB |

The JRE is the runtime only. Alpine reduces the OS layer further by replacing glibc with musl libc. Result: ~90MB base instead of ~400MB.

**Layer extraction instead of fat JAR copy**

`java -Djarmode=layertools -jar app.jar extract` splits the JAR into four directories based on how often they change:

```
/extracted/
├── dependencies/        ← third-party JARs (Hibernate, Jackson, Spring) — rarely change
├── spring-boot-loader/  ← Spring Boot loader classes — rarely change
├── snapshot-dependencies/ ← SNAPSHOT JARs — occasionally change
└── application/         ← your compiled code — changes every build
```

Each `COPY --from=builder` is a separate Docker layer. When you rebuild after changing only application code, Docker reuses the `dependencies`, `spring-boot-loader`, and `snapshot-dependencies` layers from cache. Without layering, every rebuild copies the entire 160MB of JARs again.

**`org.springframework.boot.loader.launch.JarLauncher`**

This is the Spring Boot launcher class embedded in the `spring-boot-loader` layer. It knows how to find application classes in the exploded directory structure. Do not use `java -jar` here — there is no JAR to jar-launch from; the layers are extracted directories.

## Verifying the layer list

Before building, inspect what layers the JAR will produce:

```bash
cd ~/.kube-dojo-work/course-41/07-build-a-lean-image
mvn package -DskipTests
java -Djarmode=layertools -jar target/*.jar list
# dependencies
# spring-boot-loader
# snapshot-dependencies
# application
```

## Going further: distroless

For < 100MB total and no shell attack surface:

```dockerfile
FROM gcr.io/distroless/java21-debian12
WORKDIR /app
COPY --from=builder /extracted/dependencies/ ./
COPY --from=builder /extracted/spring-boot-loader/ ./
COPY --from=builder /extracted/snapshot-dependencies/ ./
COPY --from=builder /extracted/application/ ./
ENTRYPOINT ["java", "org.springframework.boot.loader.launch.JarLauncher"]
```

Distroless images have no shell, no package manager, no `/bin/sh` — they cannot be exec'd into. For debugging, use `gcr.io/distroless/java21-debian12:debug` which adds busybox.
