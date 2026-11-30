# JVM and the Runtime

SAP S/4HANA Cloud runs thousands of JVM processes serving concurrent finance workloads. A 300ms stop-the-world GC pause on a document-posting endpoint triggers timeout cascades across dependent services — Accounts Payable, Cost Center Allocation, and the audit trail all wait behind the stalled thread pool. Understanding what the JVM is actually doing underneath Spring Boot is the difference between guessing at flags and knowing which knob to turn.

This module covers the JVM memory layout, class loading delegation, JIT compilation tiers, and escape analysis — the internals that determine whether your service handles 10k RPS or falls over at 2k.

---

## 1. Memory Regions

The JVM carves the process address space into distinct regions. Each has its own pressure signals and OOM variants.

```
┌─────────────────────────────────────────────────────────────────────┐
│                        JVM Process Memory                           │
│                                                                     │
│  ┌─────────────────────────────────────────────────┐  Heap         │
│  │  Young Generation                               │  (-Xmx)       │
│  │  ┌───────────┐ ┌──────────┐ ┌──────────┐       │               │
│  │  │   Eden    │ │Survivor 0│ │Survivor 1│       │               │
│  │  │  (most    │ │  (from)  │ │  (to)   │       │               │
│  │  │  allocs)  │ │          │ │         │       │               │
│  │  └───────────┘ └──────────┘ └──────────┘       │               │
│  ├─────────────────────────────────────────────────┤               │
│  │  Old Generation (tenured)                       │               │
│  │  Objects that survived N minor GCs              │               │
│  └─────────────────────────────────────────────────┘               │
│                                                                     │
│  ┌──────────────────────────────┐  Metaspace (off-heap by default) │
│  │  Class metadata, method      │  (-XX:MaxMetaspaceSize)          │
│  │  bytecode, interned strings  │  Grows until limit or OOM        │
│  └──────────────────────────────┘                                  │
│                                                                     │
│  ┌────────────────┐  Thread stacks (-Xss per thread, default 512k) │
│  │ Thread 1 stack │  200 Tomcat threads × 512k = 100MB minimum     │
│  │ Thread 2 stack │                                                 │
│  │ Thread N stack │                                                 │
│  └────────────────┘                                                 │
│                                                                     │
│  ┌────────────────────────────────────────────────────┐            │
│  │  Code Cache  (-XX:ReservedCodeCacheSize, def 240MB)│            │
│  │  JIT-compiled native code lives here               │            │
│  └────────────────────────────────────────────────────┘            │
│                                                                     │
│  Direct Buffers: ByteBuffer.allocateDirect() — bypasses heap GC    │
│  tracked by -XX:MaxDirectMemorySize (default = -Xmx value)         │
└─────────────────────────────────────────────────────────────────────┘
```

**Key OOM variants:**

| Exception message | Failing region | Flag to investigate |
|---|---|---|
| `Java heap space` | Eden/Old Gen | `-Xmx`, `-Xms` |
| `Metaspace` | Class metadata | `-XX:MaxMetaspaceSize` |
| `unable to create native thread` | Thread stacks | `-Xss`, thread count |
| `Direct buffer memory` | Off-heap direct | `-XX:MaxDirectMemorySize` |
| `CodeCache is full` | JIT code cache | `-XX:ReservedCodeCacheSize` |

**Metaspace replaced PermGen in Java 8.** PermGen was fixed-size and caused `java.lang.OutOfMemoryError: PermGen space` in long-running app servers that loaded many classloaders (OSGi, JSPs, hot reload). Metaspace grows dynamically from native memory up to `-XX:MaxMetaspaceSize`. In containerised environments without that flag, it can grow unchecked and trigger an OS OOM kill — set it.

---

## 2. Class Loading and the Delegation Model

The JVM uses three built-in classloaders arranged in a parent-delegation hierarchy:

```
Bootstrap ClassLoader (C++)
  └─ loads rt.jar / java.* classes (java.lang, java.util, etc.)
       │
       ▼
Extension / Platform ClassLoader
  └─ loads jdk.* modules (Java 9+ module system)
       │
       ▼
Application (System) ClassLoader
  └─ loads your application classpath — Spring jars, your code
       │
       ▼
(optional) Custom ClassLoaders
  └─ OSGi bundles, WAR classloaders, Spring Boot FatJar loader
```

**Delegation model:** When any classloader is asked to load `com.example.OrderService`, it first asks its parent. The parent asks its parent. If nobody has it, the original classloader loads it. This prevents user code from replacing `java.lang.String`.

**ClassCastException from class identity mismatch:** If class `Foo` is loaded by classloader A and also by classloader B, `(Foo) obj` throws `ClassCastException` even though both represent `Foo`. This happens when Spring Boot's DevTools restart classloader and the base classloader both load the same type — common with CGLIB proxies and hot-reload setups.

```java
// Diagnose which classloader loaded a class:
Class<?> clazz = OrderService.class;
System.out.println(clazz.getClassLoader());
// sun.misc.Launcher$AppClassLoader@... (application)
// or null (bootstrap — for java.lang.*)
```

---

## 3. JIT Compilation — Tiered Compilation

The JVM does not compile bytecode to native code once at startup. It profiles methods at runtime and recompiles hot paths with increasingly aggressive optimisations.

**Compilation tiers (Java 8+ with `-XX:+TieredCompilation` on by default):**

| Tier | Name | Description |
|---|---|---|
| 0 | Interpreted | Pure interpreter, no compilation |
| 1 | C1 no-profile | Fast compile, no profiling |
| 2 | C1 limited-profile | Compile + invocation/back-edge counters |
| 3 | C1 full-profile | Full profiling (branch probabilities, type info) |
| 4 | C2 | Heavily optimised native code, deoptimises on wrong assumptions |

**Thresholds:** A method becomes C1-compiled after ~2000 invocations (configurable via `-XX:Tier3InvocationThreshold`). It escalates to C2 after ~15000 (`-XX:Tier4InvocationThreshold`). Benchmarks that measure the first 10k calls are measuring interpreter + C1 warm-up, not steady-state throughput.

**GraalVM as C2 drop-in:** `-XX:+UseJVMCICompiler` replaces C2 with the Graal JIT. It applies more aggressive scalar replacement and partial escape analysis. For long-running SAP services, Graal JIT (not native-image) can improve throughput 5–15% on CPU-bound workloads. Test with `-Djvmci.Compiler=graal` on GraalVM JDK.

**AOT compilation (Java 20+, Spring Boot 3.0+):** `spring-boot:process-aot` generates ahead-of-time hints and Spring AOT reduces reflection/proxy overhead at startup. This compresses the warm-up window from minutes to seconds for SAP Cloud services that scale in and out frequently.

---

## 4. Escape Analysis and Stack Allocation

The JIT performs **escape analysis** to determine whether an object created inside a method can outlive that method. If it cannot escape (not stored in a field, not passed to another thread, not returned), the JVM can:

- **Stack-allocate** it — no heap pressure, no GC involvement.
- **Scalar replace** it — decompose the object into primitive locals entirely.
- **Elide locks** — `synchronized(localObject)` where `localObject` doesn't escape becomes a no-op.

```java
// This Point may be stack-allocated — it doesn't escape
public double computeDistance(double x1, double y1, double x2, double y2) {
    Point p1 = new Point(x1, y1);  // escape analysis: p1 does not escape
    Point p2 = new Point(x2, y2);  // escape analysis: p2 does not escape
    return Math.sqrt(Math.pow(p2.x - p1.x, 2) + Math.pow(p2.y - p1.y, 2));
    // JIT may scalar-replace p1/p2 into 4 double locals — zero heap allocation
}

// This Point escapes — it's stored in a field
private Point lastPoint;
public void track(double x, double y) {
    lastPoint = new Point(x, y);  // escapes to field → heap allocated
}
```

**What defeats escape analysis:**
- Storing the object in a static field or instance field.
- Passing it to a method that the JIT cannot inline (virtual dispatch, reflection, `MethodHandle`).
- Passing it to a different thread (even via a `final` field read by another thread).
- Objects larger than a JIT-internal size threshold (~8 fields).

**Verify with:** `-XX:+PrintEscapeAnalysis -XX:+PrintEliminateAllocations` (verbose JIT logs, use in dev only).

---

## 5. PrintFlagsFinal — Reading the JVM's Configuration

```bash
# See all flags with their effective values (after ergonomics / command-line overrides)
java -XX:+PrintFlagsFinal -version 2>&1 | grep -E "HeapSize|GC|CodeCache" | head -20

# Example output:
#    uintx InitialHeapSize       = 268435456  {product} {ergonomic}
#    uintx MaxHeapSize           = 4294967296 {product} {ergonomic}
#     uint ConcGCThreads         = 3          {product} {ergonomic}
#     bool UseG1GC               = true       {product} {ergonomic}
#    uintx ReservedCodeCacheSize = 251658240  {product} {pd default}

# In a running process:
jcmd <pid> VM.flags
# or
jcmd <pid> VM.system_properties
```

**Ergonomic defaults:** JVM auto-configures heap size based on available RAM. In a container with 4GB limit, it sets `-Xmx` to ~1GB (25% of container memory). Override explicitly: `-Xms512m -Xmx2g`. The `{ergonomic}` label in `PrintFlagsFinal` means the JVM chose it, not you.

**Container-awareness:** Java 8u191+ and Java 10+ respect cgroup memory limits via `-XX:+UseContainerSupport` (on by default). Without it, the JVM sees host RAM (say 64GB) and allocates a 16GB heap inside a 4GB container → OOM kill. Always verify with `java -XshowSettings:vm -version` inside the container.

---

## Code Snippet 1 — JVM Startup Introspection in Spring Boot

```java
package com.example.jvmdojo;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationStartedEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

import java.lang.management.ManagementFactory;
import java.lang.management.MemoryMXBean;
import java.lang.management.RuntimeMXBean;
import java.util.List;

@Component
public class JvmStartupLogger {

    private static final Logger log = LoggerFactory.getLogger(JvmStartupLogger.class);

    @EventListener(ApplicationStartedEvent.class)
    public void logJvmContext() {
        RuntimeMXBean runtime = ManagementFactory.getRuntimeMXBean();
        MemoryMXBean memory = ManagementFactory.getMemoryMXBean();

        List<String> jvmArgs = runtime.getInputArguments();
        long heapMax = memory.getHeapMemoryUsage().getMax();
        long nonHeapMax = memory.getNonHeapMemoryUsage().getMax();

        log.info("JVM args: {}", jvmArgs);
        log.info("Heap max: {} MB", heapMax / 1024 / 1024);
        log.info("Non-heap (metaspace+codecache) committed: {} MB",
                memory.getNonHeapMemoryUsage().getCommitted() / 1024 / 1024);
        log.info("JVM name: {} version: {}", runtime.getVmName(), runtime.getVmVersion());
        log.info("Uptime: {} ms", runtime.getUptime());

        // Warn if heap was left to ergonomics (no explicit -Xmx)
        boolean hasExplicitXmx = jvmArgs.stream().anyMatch(a -> a.startsWith("-Xmx"));
        if (!hasExplicitXmx) {
            log.warn("No explicit -Xmx set — JVM chose {} MB via ergonomics. "
                    + "Set explicit heap in containers.", heapMax / 1024 / 1024);
        }
    }
}
```

---

## Code Snippet 2 — Escape Analysis Benchmark Endpoint

```java
package com.example.jvmdojo;

import org.springframework.web.bind.annotation.GetMapping;
import org.springframework.web.bind.annotation.RequestMapping;
import org.springframework.web.bind.annotation.RestController;

import java.util.Map;

/**
 * Demonstrates the effect of escape analysis.
 * Run with -XX:+PrintEscapeAnalysis -XX:+PrintEliminateAllocations in dev JVM args
 * to see the JIT marking stackAllocate's Point objects as "NoEscape".
 */
@RestController
@RequestMapping("/jvm")
public class EscapeAnalysisController {

    private static final int ITERATIONS = 1_000_000;

    // Point that does NOT escape — JIT can scalar-replace
    private static double computeDistanceLocal(double x1, double y1, double x2, double y2) {
        // These two record instances may be fully eliminated by scalar replacement
        record Point(double x, double y) {}
        Point p1 = new Point(x1, y1);
        Point p2 = new Point(x2, y2);
        double dx = p2.x() - p1.x();
        double dy = p2.y() - p1.y();
        return Math.sqrt(dx * dx + dy * dy);
    }

    @GetMapping("/escape-benchmark")
    public Map<String, Object> benchmark() {
        // Warm-up pass so JIT has compiled by the time we measure
        for (int i = 0; i < 10_000; i++) {
            computeDistanceLocal(0, 0, i, i);
        }

        long start = System.nanoTime();
        double sum = 0;
        for (int i = 0; i < ITERATIONS; i++) {
            sum += computeDistanceLocal(0, 0, i, i);
        }
        long elapsedMs = (System.nanoTime() - start) / 1_000_000;

        return Map.of(
                "iterations", ITERATIONS,
                "elapsedMs", elapsedMs,
                "checksum", sum,  // prevent dead-code elimination
                "note", "With escape analysis, no heap allocation for Point records"
        );
    }
}
```

---

## Debugging

| Symptom | Likely cause | Fix |
|---|---|---|
| `OutOfMemoryError: Java heap space` during load | Heap too small or memory leak in old gen | Heap dump with `jcmd <pid> GC.heap_dump /tmp/heap.hprof`; analyse with Eclipse MAT |
| `OutOfMemoryError: Metaspace` after hot redeploys | ClassLoader leak — old classloaders not GC'd | Profile with `-XX:+TraceClassLoading -XX:+TraceClassUnloading`; check static caches holding Class refs |
| `OutOfMemoryError: Direct buffer memory` | Netty ByteBuf or NIO channels not released | Add `-XX:MaxDirectMemorySize=512m` and monitor `java_nio_buffer_pool_used_memory` via JMX |
| `CodeCache is full. Compiler has been disabled.` | Too many compiled methods; default 240MB exhausted | `-XX:ReservedCodeCacheSize=512m`; also check for classloader explosion creating redundant compiled versions |
| `Cannot allocate memory` from native code | Thread stack exhaustion (too many threads × -Xss) | Reduce thread pool sizes; use virtual threads (Java 21) or reactive model |
| Slow startup on first requests | JIT warming up; C1→C2 transition | Pre-warm with `/actuator/health` calls in readiness probe; use `spring-context-indexer` to speed bean scanning |
| `ClassCastException` on a class you own | Same class loaded by two classloaders | Print `getClass().getClassLoader()` on both sides; ensure single classloader scope |

---

## Checkpoint

1. **What is the difference between the heap and metaspace, and what flag controls the maximum size of each?**
   > Heap holds object instances; controlled by `-Xmx`. Metaspace holds class metadata and grows from native memory; cap with `-XX:MaxMetaspaceSize`. Metaspace replaced PermGen in Java 8.

2. **A container has 4GB RAM. No JVM flags are set. What heap size does Java allocate, and why is this potentially dangerous?**
   > Approximately 1GB (25% ergonomic default of container limit with `-XX:+UseContainerSupport`). Dangerous if other processes or direct buffers need that RAM — the remaining 3GB can still cause OOM kill if not accounted for.

3. **Explain the class delegation model. If `AppClassLoader` is asked to load `java.lang.String`, what happens?**
   > AppClassLoader delegates to ExtClassLoader, which delegates to Bootstrap. Bootstrap finds and loads `java.lang.String` from the JDK. AppClassLoader never touches it. This prevents user code from shadowing JDK classes.

4. **A method is called 1000 times. At which tier is it executing? At 15000 times?**
   > At 1000: likely Tier 1-3 (C1). C1 compilation triggers around 2000 invocations. At 15000: likely Tier 4 (C2) full optimisation, deoptimisable if type assumptions break.

5. **What is scalar replacement and what must be true for the JIT to apply it?**
   > The JIT decomposes an object into its primitive fields, eliminating the allocation entirely. The object must not escape the method — not stored in fields, not passed to unresolvable virtual calls, not shared with other threads.

6. **What JVM flag reveals all effective flag values including ergonomic choices?**
   > `-XX:+PrintFlagsFinal`. Run as `java -XX:+PrintFlagsFinal -version 2>&1 | grep HeapSize`. The `{ergonomic}` label means JVM auto-selected it.

7. **A Spring Boot service logs OOM in metaspace after every Kubernetes rolling deploy but recovers. What is the likely cause?**
   > CGLIB-generated proxy classes or Hibernate-generated entity proxies from the previous deployment are still referenced somewhere (static cache, thread-local), preventing the old AppClassLoader from being GC'd. The class metadata accumulates until metaspace is exhausted.

8. **How does GraalVM JIT differ from C2, and when would you choose it over the default?**
   > Graal JIT (via JVMCI) applies more aggressive optimisations than C2: better scalar replacement, partial escape analysis, improved inlining decisions. Choose it for long-running CPU-bound services where steady-state throughput matters more than startup time, and where you've verified it doesn't regress latency on your workload.

➡ Next: **Spring Core Done Right** — DI internals, proxy mechanics, and the `@Transactional` self-invocation trap that silently skips transaction boundaries.
