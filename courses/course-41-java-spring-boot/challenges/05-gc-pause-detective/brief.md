# GC Pause Detective

A SAP BTP event-processing service handles 50,000 events per second. Every 30 minutes the service goes quiet for 2 seconds — cascading timeouts fire across six downstream consumers, Slack lights up, and the on-call engineer stares at a GC log they cannot parse.

The heap is 512MB, the JVM uses G1GC, and the application team swears "we didn't change anything." Your job is to read the evidence and name the three root causes.

## Setup

```bash
bash courses/course-41-java-spring-boot/challenges/05-gc-pause-detective/setup.sh
```

This plants two evidence files in `~/.kube-dojo-work/course-41/05-gc-pause-detective/`:

| File | Contents |
|------|----------|
| `gc.log` | G1GC unified log output from a 60-second window of the incident |
| `heap-histogram.txt` | `jcmd <pid> GC.class_histogram` output from the same window |

It also plants `check-answers.sh` which accepts your three findings and reveals the flag if correct.

## Mission

Analyze both files and identify the **three root causes** of the GC pauses. When you have them, run:

```bash
cd ~/.kube-dojo-work/course-41/05-gc-pause-detective
./check-answers.sh <cause1> <cause2> <cause3>
```

The expected keywords (order does not matter, case-insensitive):
- `humongous`
- `string_churn`
- `high_allocation_rate`

## Analysis paths

**GC log — humongous allocations:**
```bash
grep -i "humongous" gc.log
```
G1GC logs `(G1 Humongous Allocation)` as the GC reason when an object too large for the young generation (>50% of the region size) forces a concurrent-start pause.

**GC log — allocation rate:**
```bash
grep "Pause Young" gc.log | awk '{print $1, $NF}'
```
Count how many Young GC pauses happen per second. At steady state G1 targets one pause every few seconds; more than one per second means allocation is outrunning the collector.

**Heap histogram — string churn:**
```bash
grep -E "(java\.lang\.String|ProcessingBuffer|\[B)" heap-histogram.txt
```
`java.lang.String` instance count in the millions with no corresponding long-lived business objects means strings are being created in a hot loop and immediately discarded — high allocation churn.

## Why it matters

- **Humongous objects** bypass Eden and go directly into old-gen humongous regions. This triggers a concurrent-mark cycle on every allocation (the `Concurrent Start` pause reason), making GC run far more frequently than the heap fill rate would otherwise require.
- **String churn** in hot loops creates millions of short-lived objects, saturating Eden and forcing back-to-back Young GC pauses.
- **High allocation rate** (combined effect) means the GC cannot reclaim fast enough — eventually a Full GC compaction pause (2+ seconds) is the only way to recover headroom.

## Verify

```bash
cd ~/.kube-dojo-work/course-41/05-gc-pause-detective
./check-answers.sh humongous string_churn high_allocation_rate
```

Correct answers reveal the flag.
