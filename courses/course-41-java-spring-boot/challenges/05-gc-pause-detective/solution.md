# Solution — GC Pause Detective

## Reading the GC Log

The three root causes are all visible in the evidence files. Here is how to extract each one.

### Cause 1 — Humongous Object Allocations

```bash
grep "Humongous" gc.log
```

Output:
```
[8.102s][info][gc] GC(10) Pause Young (Concurrent Start) (G1 Humongous Allocation) 256M->48M(512M) 142.891ms
[13.004s][info][gc] GC(18) Pause Young (Concurrent Start) (G1 Humongous Allocation) 320M->56M(512M) 158.334ms
[16.001s][info][gc] GC(24) Pause Young (Concurrent Start) (G1 Humongous Allocation) 384M->64M(512M) 198.445ms
[25.002s][info][gc] GC(41) Pause Young (Concurrent Start) (G1 Humongous Allocation) 256M->52M(512M) 161.223ms
```

**What is happening:** G1 divides the heap into equal-sized regions (here 4MB). An object larger than 50% of a region (> 2MB) is classified as "humongous" and cannot fit in Eden. G1 must find contiguous old-gen regions for it and immediately starts a concurrent mark cycle. This is expensive — each humongous allocation triggers an extra GC cycle regardless of heap occupancy.

**Evidence from heap histogram:** `com.example.EventProcessor$ProcessingBuffer` has 12 instances totalling 132MB — approximately 11MB per instance. Each instance is nearly 3× the region size.

**Fix:** One of:
1. Increase region size: `-XX:G1HeapRegionSize=16m` — now the threshold for humongous is 8MB, and 11MB objects are still humongous. Better: `-XX:G1HeapRegionSize=32m`.
2. Eliminate the large allocation: use a pool of smaller `ByteBuffer` instances instead of allocating a fresh 11MB buffer per event batch.
3. Reuse `ProcessingBuffer` via an object pool (Apache Commons Pool2 or manual ThreadLocal).

### Cause 2 — String Allocation Churn

```bash
grep "String" heap-histogram.txt
```

```
   2:       6234891      149637384  java.lang.String
```

6.2 million `String` instances at snapshot time. For a service processing events that are not primarily text-heavy, this indicates strings are created in a hot loop — for example, constructing a log message on every event (`"Processing event " + eventId`), building JSON keys as new String objects, or converting `byte[]` → `String` on each message without reuse.

**Fix:**
- Use `StringBuilder` and append to a reusable instance per thread (via `ThreadLocal<StringBuilder>`).
- Use `String.format` cache or templated log messages (`log.debug("Processing event {}", eventId)` — SLF4J defers the string concatenation until log level is active).
- Intern or cache repeated string values that derive from an enum-like domain (event types, routing keys).

### Cause 3 — High Allocation Rate (GC Frequency)

```bash
grep "Pause Young" gc.log | wc -l
```

42 Young GC pauses in 25 seconds = 1.68 pauses/second. G1GC with a 512MB heap and a `-XX:MaxGCPauseMillis=200` target should produce roughly one pause every 3–5 seconds at normal allocation rates. 1.68/second means Eden is filling faster than the collector can handle it.

Combined with the string churn and humongous allocations, the allocation rate overwhelms G1 and eventually forces a Full GC compaction (line `GC(38) Pause Full ... 2104.332ms`).

**Fix:**
- Fix the upstream causes (humongous objects, string churn). Allocation rate is a symptom.
- Tune young generation size: `-XX:G1NewSizePercent=30 -XX:G1MaxNewSizePercent=50` to give Eden more headroom.
- If the service is I/O-bound and can tolerate a larger heap, increase `-Xmx` to reduce the fill ratio.

## Why the Full GC happened

Each humongous allocation triggered a concurrent mark. If concurrent marking cannot complete before the heap fills (concurrent mode failure), G1 falls back to a stop-the-world Full GC compaction. At line 38 in the log: `480M->120M(512M) 2104.332ms` — 2.1 seconds of complete stop. That is the incident.

## SAP context

In SAP BTP's document management pipeline, the equivalent was `IDocPayloadBuffer` being allocated per document, each carrying an XML byte array sized to the largest permitted IDoc (~6MB on a 4MB G1 region). Switching to a `ThreadLocal<byte[]>` pool of fixed-size buffers eliminated the humongous allocation class entirely.
