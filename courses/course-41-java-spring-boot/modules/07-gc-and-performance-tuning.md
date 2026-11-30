# GC and Performance Tuning

Netflix runs ZGC on its media delivery service with 100 GB heaps to keep GC pause times under 1 ms, ensuring smooth streaming start times globally. SAP BTP's high-throughput event processing service saw a 40% throughput increase after switching from G1GC to ZGC and fixing allocation hotspots identified with async-profiler — the allocation churn from short-lived `StringBuilder` chains was creating 2 GB/s of garbage pressure, forcing minor GCs every 200 ms.

---

## 1. G1GC — the production default

G1 (Garbage First) divides the heap into equal-sized regions (1–32 MB, chosen automatically or via `-XX:G1HeapRegionSize`). Regions are tagged as Eden, Survivor, Old, or Humongous dynamically.

```
 Heap layout (G1, 4 GB heap, 2 MB regions → 2048 regions)
 ┌──────────────────────────────────────────────────────────┐
 │ E  E  E  E  S  S  O  O  O  H* O  E  E  E  E  F  F  F  │
 │ (E=Eden, S=Survivor, O=Old, H=Humongous, F=Free)        │
 └──────────────────────────────────────────────────────────┘
```

**Key GC cycle types:**
- **Young GC**: evacuates all Eden and Survivor regions. Stop-the-world but short (< 50 ms target).
- **Concurrent marking**: runs concurrently with application threads; identifies which old-gen objects are live.
- **Mixed GC**: after concurrent marking, reclaims highest-garbage old regions alongside young regions.
- **Full GC**: single-threaded STW, last resort on allocation failure. G1 avoids this — if it happens frequently, increase heap or tune allocation.

**Key flags:**

```bash
-XX:+UseG1GC                        # default since Java 9
-XX:MaxGCPauseMillis=200            # target pause (not a guarantee)
-XX:G1HeapRegionSize=4m             # override region size (must be power of 2, 1–32 MB)
-XX:G1NewSizePercent=20             # min young gen size (% of heap)
-XX:G1MaxNewSizePercent=40          # max young gen size (% of heap)
-XX:InitiatingHeapOccupancyPercent=45  # start concurrent marking at 45% heap used
-XX:G1ReservePercent=10             # 10% headroom to absorb allocation spikes
```

**Humongous objects** are allocations larger than 50% of the region size (> 1 MB for 2 MB regions). They bypass the young generation, go directly into consecutive old-generation regions, and are collected only during mixed GC or full GC. This is the most common cause of unexpected long pauses in G1 — large `byte[]` for HTTP responses, large collections, or large strings.

Diagnose with:
```bash
-XX:+PrintGCDetails -XX:+PrintGCDateStamps -Xloggc:/tmp/gc.log
# Look for "Humongous" regions in the log
```

---

## 2. ZGC — sub-millisecond pauses

ZGC (Z Garbage Collector) keeps pause times below 1 ms regardless of heap size, using **colored pointers** (metadata bits in the 64-bit pointer) and **load barriers** (code injected at every pointer dereference) to do marking and compaction concurrently with the application.

```bash
-XX:+UseZGC               # production-ready Java 15+; generational ZGC in Java 21
-XX:+UseGenerationalZGC   # Java 21: generational ZGC improves throughput for short-lived objects
-XX:SoftMaxHeapSize=3g    # soft ceiling; GC triggers earlier to avoid hard max (prevents OOM)
-XX:ZUncommitDelay=300    # return unused memory to OS after 300s (useful in containers)
```

**Tradeoffs vs G1:**
- Lower latency (< 1 ms pauses) vs G1's 10–200 ms pauses.
- Higher CPU overhead: load barriers run on every pointer read — expect 5–15% more CPU.
- Worse throughput than G1 under CPU-constrained environments.

**When to choose ZGC:**
- Heap > 4 GB.
- Latency-sensitive APIs (p99 SLOs < 50 ms).
- You have headroom CPU (cloud VMs with dedicated cores).

**When to stay on G1:**
- Heap < 2 GB.
- CPU-constrained (shared VMs, tight K8s requests).
- Throughput > latency is the priority (batch jobs, ETL).

---

## 3. Shenandoah

Shenandoah is an alternative concurrent compaction GC with similar goals to ZGC but a different architecture. It uses **Brooks pointers** (forwarding pointers) rather than colored pointers. Available in mainline OpenJDK 12+.

```bash
-XX:+UseShenandoahGC
-XX:ShenandoahGCHeuristics=adaptive   # default; also: static, compact, aggressive
-XX:ShenandoahUnloadClassesFrequency=1  # unload unused classes each cycle
```

Shenandoah and ZGC are roughly equivalent in pause latency. Shenandoah can be slightly better on medium-sized heaps (1–8 GB). ZGC is generally preferred on Java 21+ due to generational support. For SAP CF deployments: ZGC is the better choice — the generational mode in Java 21 reduces the CPU overhead significantly.

---

## 4. Heap Sizing in Containers

The two most important container flags:

```bash
-XX:+UseContainerSupport    # default Java 11+; reads cgroup limits, not host /proc/meminfo
-XX:MaxRAMPercentage=75.0   # use 75% of container memory limit as max heap
-XX:InitialRAMPercentage=50.0  # start at 50% to avoid resize pauses
```

**Always set `-Xms` = `-Xmx` in production** to prevent heap resize pauses. Kubernetes memory requests and limits:

```yaml
resources:
  requests:
    memory: "512Mi"
  limits:
    memory: "1Gi"
```

With `MaxRAMPercentage=75` and a 1 Gi limit, max heap = 768 MB. The JVM's native memory (metaspace, code cache, thread stacks, off-heap) needs the remaining 25%+. For a typical Spring Boot app: 150–250 MB native memory. With 1 Gi limit and 768 MB heap, you have ~280 MB for native — tight but workable. At 2 Gi limit with 75%, heap = 1.5 GB and native = ~500 MB — comfortable.

**Native Memory Tracking:**
```bash
# Enable NMT at startup
-XX:NativeMemoryTracking=summary

# Query at runtime
jcmd <pid> VM.native_memory summary
```

Output shows: Java heap, Class (metaspace), Code (code cache), Thread (stack), GC, Internal. If total native exceeds the container limit beyond heap, the OOM killer (not JVM) kills the process — `dmesg | grep oom-kill` shows this.

---

## 5. Allocation Profiling with async-profiler

async-profiler samples allocation events using JVMTI's `SampledObjectAlloc` event — extremely low overhead (< 1% CPU).

```bash
# Attach to running JVM, profile allocations for 60 seconds
./profiler.sh -e alloc -d 60 -f /tmp/alloc.jfr <pid>

# Or start from JVM flags (Flight Recorder based)
-XX:StartFlightRecording=duration=120s,filename=/tmp/app.jfr,settings=profile

# Convert to flamegraph (async-profiler converter)
java -cp converter.jar jfr2flame /tmp/alloc.jfr /tmp/alloc.html
```

**Reading allocation flame graphs:** Width = proportion of allocations. Hot frames at the top. Look for:
- `StringBuilder.append` chains → replace with `String.format` or pre-sized `StringBuilder`.
- Large `byte[]` allocations → suspect large HTTP responses or serialization.
- Many small `ArrayList` creations → reuse or use `List.of()` for immutable.
- `HashMap` / `LinkedList` with default capacity → size them at construction.

**`jcmd` for heap snapshots:**
```bash
jcmd <pid> GC.heap_info
jcmd <pid> VM.uptime
# Full heap dump (careful — STW pause on large heaps)
jcmd <pid> GC.heap_dump /tmp/heap.hprof
```

---

## 6. Code Snippet 1 — GC Diagnostics on Startup

```java
package com.example.gc;

import org.slf4j.Logger;
import org.slf4j.LoggerFactory;
import org.springframework.boot.context.event.ApplicationStartedEvent;
import org.springframework.context.event.EventListener;
import org.springframework.stereotype.Component;

import java.lang.management.GarbageCollectorMXBean;
import java.lang.management.ManagementFactory;
import java.lang.management.MemoryMXBean;
import java.lang.management.MemoryUsage;
import java.util.List;

@Component
public class JvmGcStartupDiagnostics {

    private static final Logger log = LoggerFactory.getLogger(JvmGcStartupDiagnostics.class);

    @EventListener(ApplicationStartedEvent.class)
    public void logGcInfo() {
        List<GarbageCollectorMXBean> gcBeans = ManagementFactory.getGarbageCollectorMXBeans();

        for (GarbageCollectorMXBean gc : gcBeans) {
            log.info("GC collector: name={}, pools={}",
                    gc.getName(),
                    String.join(", ", gc.getMemoryPoolNames()));
        }

        // Identify collector family
        String gcName = gcBeans.isEmpty() ? "unknown" : gcBeans.getFirst().getName();
        String gcFamily = detectGcFamily(gcName);
        log.info("GC family detected: {}", gcFamily);

        MemoryMXBean memBean = ManagementFactory.getMemoryMXBean();
        MemoryUsage heap = memBean.getHeapMemoryUsage();
        log.info("Heap: init={}MB, used={}MB, committed={}MB, max={}MB",
                heap.getInit() / 1_048_576,
                heap.getUsed() / 1_048_576,
                heap.getCommitted() / 1_048_576,
                heap.getMax() / 1_048_576);

        MemoryUsage nonHeap = memBean.getNonHeapMemoryUsage();
        log.info("NonHeap (Metaspace+CodeCache): committed={}MB",
                nonHeap.getCommitted() / 1_048_576);
    }

    private String detectGcFamily(String gcName) {
        if (gcName.contains("G1")) return "G1GC";
        if (gcName.contains("ZGC") || gcName.contains("Z ")) return "ZGC";
        if (gcName.contains("Shenandoah")) return "Shenandoah";
        if (gcName.contains("Parallel")) return "Parallel GC";
        return "Serial/Unknown";
    }
}
```

---

## 7. Code Snippet 2 — Custom Micrometer GC Metrics

```java
package com.example.gc;

import io.micrometer.core.instrument.Gauge;
import io.micrometer.core.instrument.MeterRegistry;
import jakarta.annotation.PostConstruct;
import org.springframework.stereotype.Component;

import java.lang.management.GarbageCollectorMXBean;
import java.lang.management.ManagementFactory;
import java.util.List;

@Component
public class GcMetricsContributor {

    private final MeterRegistry meterRegistry;

    public GcMetricsContributor(MeterRegistry meterRegistry) {
        this.meterRegistry = meterRegistry;
    }

    @PostConstruct
    public void registerMetrics() {
        List<GarbageCollectorMXBean> gcBeans = ManagementFactory.getGarbageCollectorMXBeans();

        for (GarbageCollectorMXBean gc : gcBeans) {
            String gcName = gc.getName().replace(" ", "_").toLowerCase();

            Gauge.builder("jvm.gc.collections.total", gc, GarbageCollectorMXBean::getCollectionCount)
                    .tag("gc", gcName)
                    .description("Total GC collection count")
                    .register(meterRegistry);

            Gauge.builder("jvm.gc.pause.total.ms", gc, GarbageCollectorMXBean::getCollectionTime)
                    .tag("gc", gcName)
                    .description("Total GC pause time in milliseconds")
                    .register(meterRegistry);
        }
    }
}
```

Note: Spring Boot auto-registers `JvmGcMetrics` from micrometer-core that already covers these. Use this pattern for custom metrics not in the standard set, or when you need to add business-context tags.

---

## 8. String Deduplication and JFR

```bash
# G1 only — JVM maintains a table of unique char[] backing arrays
# Objects are deduplicated in the background by a concurrent GC thread
-XX:+UseStringDeduplication
-XX:StringDeduplicationAgeThreshold=3   # deduplicate after 3 minor GCs (default)

# JVM Flight Recorder — production-safe, < 2% overhead
-XX:+FlightRecorder
# Start a recording via jcmd (no restart needed)
jcmd <pid> JFR.start duration=60s name=MyRecording filename=/tmp/app.jfr settings=profile
# Stop early
jcmd <pid> JFR.stop name=MyRecording
# Dump without stopping
jcmd <pid> JFR.dump name=MyRecording filename=/tmp/app-snap.jfr
```

String dedup is valuable when you cache many equal strings: configuration keys, enum names serialized to strings, repeated JSON field names. It is NOT a substitute for fixing allocation hotspots — it only deduplicates `String` backing arrays, not the `String` objects themselves.

---

## Debugging

| Symptom | Cause | Fix |
|---------|-------|-----|
| Frequent `Humongous allocation` in GC log, long mixed GC pauses | Objects > 50% of G1 region size allocated in hot path (large `byte[]`, large `ArrayList`) | Increase `-XX:G1HeapRegionSize` to 8 or 16 MB; or fix the allocation (stream large responses, pre-size collections) |
| p99 latency spikes correlate with GC pauses | G1 mixed GC on full old gen | Switch to ZGC with `-XX:+UseGenerationalZGC` (Java 21); or increase heap to reduce mixed GC frequency |
| Container OOM kill despite heap within limit | Native memory (threads, metaspace, code cache) exceeds container limit | Add `-XX:MaxMetaspaceSize=256m -XX:ReservedCodeCacheSize=128m`; reduce thread count or use virtual threads |
| CodeCache full warning, JIT deoptimizations | Default code cache 240 MB hit at large scale | `-XX:ReservedCodeCacheSize=512m`; or switch to tiered compilation + increased cache |
| async-profiler shows `String.format` as top allocator | Hot path uses `String.format` for log messages | Use SLF4J parameterized logging `log.debug("{}", value)` — no `String` allocated unless level is enabled |
| JVM GC log shows back-to-back full GCs | Heap too small for allocation rate; metaspace growing unbounded | Increase `-Xmx`; add `-XX:MaxMetaspaceSize` to cap metaspace; check for classloader leaks with JFR |

---

## Checkpoint

1. **What is a humongous object in G1GC and why is it problematic?**
   An object allocated larger than 50% of the G1 region size. It bypasses the young generation and goes directly into old gen, consuming contiguous regions. It is only reclaimed during mixed GC or full GC, increasing pause frequency and duration.

2. **Which JVM flag makes G1 container-aware so it reads cgroup memory limits?**
   `-XX:+UseContainerSupport` (default-on since Java 11). Without it, the JVM reads host `/proc/meminfo` and sets heap to 25% of the host's RAM — often 32+ GB in a 512 MB container.

3. **ZGC uses colored pointers — what does that mean in practice for the GC pause?**
   Metadata (mark, remap bits) is stored in the unused high bits of 64-bit pointers. The GC reads and updates this metadata concurrently via load barriers — zero STW for marking/compaction. The only STW phases are very brief (< 1 ms) pause points for root scanning.

4. **Why does `-Xms` = `-Xmx` improve production performance?**
   Heap resize is a stop-the-world operation. If `-Xms` is lower than `-Xmx`, the JVM grows the heap during load ramp-up, causing STW pauses at peak traffic moments. Setting them equal eliminates resize pauses entirely.

5. **What does async-profiler's `-e alloc` mode actually sample?**
   It uses JVMTI's `SampledObjectAlloc` callback, triggered at a configurable allocation rate (every 512 KB by default). It records the call stack at the point of allocation, building a flame graph showing which code paths are responsible for the most allocated bytes.

6. **When should you NOT use `-XX:+UseStringDeduplication`?**
   When your application doesn't hold many equal string instances long enough for 3+ minor GCs (the dedup threshold). Short-lived strings are collected before deduplication runs, making the feature cost CPU with zero benefit. Profile with async-profiler to confirm string churn before enabling.

7. **What is the typical native memory overhead of a Spring Boot application, and why does it matter for K8s?**
   150–300 MB for metaspace, code cache, and thread stacks. K8s OOM kills the entire container if total memory (heap + native) exceeds `resources.limits.memory`. Set `MaxRAMPercentage` to 70–75% and validate with `-XX:NativeMemoryTracking=summary`.

8. **ZGC vs G1 at 512 MB heap and 4 vCPU shared — which do you choose?**
   G1. At 512 MB, ZGC's load barriers consume 10–15% more CPU on a shared vCPU, reducing throughput with no latency benefit (G1 pauses at 512 MB are already short). ZGC's advantages materialize at large heaps where G1 pause times grow.
