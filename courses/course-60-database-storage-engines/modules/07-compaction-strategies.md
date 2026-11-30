# Module 7 — Compaction Strategies: The RocksDB Tradeoff Triangle

## The Three Amplification Factors

Every LSM-Tree implementation must balance three competing amplification factors. This is sometimes called the **RocksDB tuning triangle** or the O'Neil tradeoff:

**Write Amplification (WA)**: bytes written to storage per byte written by the application.

```
WA = total_bytes_written_to_storage / bytes_written_by_application
```

A WA of 10 means each application byte causes 10 bytes of actual I/O. This wears out SSDs faster and consumes I/O bandwidth.

**Read Amplification (RA)**: bytes read from storage per byte of data returned to the application (for a point lookup).

```
RA = bytes_read_from_storage / bytes_in_result_set
```

High RA means slow point lookups and range scans, high I/O and CPU for decompression.

**Space Amplification (SA)**: bytes on disk per byte of live data.

```
SA = total_bytes_on_disk / bytes_of_live_data
```

High SA means dead versions accumulate faster than compaction removes them, bloating disk usage.

The fundamental law: you cannot minimise all three simultaneously. Every tuning decision trades one for another.

## Size-Tiered Compaction (STCS)

Used by: Apache Cassandra (default), HBase, early LevelDB.

**Algorithm**: When a tier accumulates N SSTables of similar size (default N=4 in Cassandra), merge all N into one SSTable that is N× larger. No key-disjoint invariant.

```
Tier 1 (1 MB SSTables): [A] [B] [C] [D]  → compact → Tier 2: [ABCD 4 MB]
Tier 2 (4 MB SSTables): [ABCD] [EFGH] [IJKL] [MNOP]  → compact → Tier 3: [... 16 MB]
```

Characteristics:
- **Low write amplification**: each key is rewritten only when its tier compacts — roughly log(N) rewrites total. Typical WA: 5–15×.
- **High space amplification**: during compaction, old SSTables + new merged SSTable coexist temporarily. Need 2× disk space. Even outside compaction, multiple versions of a key can sit across tiers. Typical SA: 1.5–3×.
- **High read amplification**: a point lookup may need to check all tiers and all SSTables within each tier (bloom filters help but impose memory cost). Typical RA: 10–30 SSTable checks for a cold read.

## Leveled Compaction (LC)

Used by: RocksDB (default for L1+), LevelDB, Pebble, TiKV.

**Algorithm**: Each level has a fixed size budget (L1 = 256 MB, L2 = 2.56 GB, L3 = 25.6 GB with `level_multiplier = 10`). When a level exceeds its budget:
1. Pick one SSTable from level Li.
2. Find all SSTables in Li+1 that have overlapping key ranges.
3. Merge-sort Li file + overlapping Li+1 files.
4. Write new SSTables to Li+1.
5. Delete the old files.

L1+ levels maintain key-disjoint invariant: a key range is owned by exactly one SSTable per level.

Characteristics:
- **High write amplification**: a key traverses each level and is rewritten each time. With level_multiplier = 10 and 7 levels: WA ≈ 10–30×.
- **Low space amplification**: at any given time, only one SSTable per level holds each key range. SA ≈ 1.1–1.2× (plus temporary during compaction: ~1.2–1.4×).
- **Low read amplification**: a point lookup checks at most one SSTable per level. RA ≈ 1 (bloom filter says absent in most levels, one disk read in the level that has the key). Range scans touch one SSTable per level.

## FIFO Compaction

Used by: time-series with TTL workloads in RocksDB.

No merging at all — just delete the oldest SSTable when the total size exceeds a budget. Keys are never moved, only new L0 flushes arrive.

WA = 1 (no compaction I/O beyond the initial write). SA = 1+ (old data accumulates until TTL eviction). RA = number of L0 files (bad for random reads, fine for append-only time-series).

## RocksDB Universal Compaction

A middle ground: sort all SSTables by age. Compact the N most-recent small files together when their total size is small relative to the next-older large file. Preserves time-ordering. Used for:
- Workloads where older data is accessed less (time-decay).
- Workloads where total data size fits in a few compacted files.

## Tradeoff Table

| Compaction | WA | RA | SA | Best For |
|---|---|---|---|---|
| Size-Tiered | Low (5–15×) | High (10–30 checks) | High (1.5–3×) | Write-heavy, TTL workloads |
| Leveled | High (10–30×) | Low (levels count) | Low (1.1–1.4×) | Read-heavy, space-constrained |
| FIFO | Very Low (1×) | Varies | High (grows unbounded) | Append-only time-series with TTL |
| Universal | Medium | Medium | Medium | Mixed, time-ordered |

## Real Numbers: RocksDB Benchmarks (NVMe SSD, 2023)

Leveled compaction on a write-heavy workload (1 KB value, random keys):
- Throughput: ~200 K writes/sec steady state.
- Write amplification: 15–25× measured.
- Compaction I/O: 3–5× of write I/O throughput.

Size-tiered on the same workload:
- Throughput: ~350 K writes/sec (less compaction overhead).
- Space amplification: 2–3× during peak compaction.
- Read latency p99: 5–10× worse than leveled (more SSTable files to check).

## Operational Signals

**Write stall** (high WA + insufficient compaction threads): watch `rocksdb.write-stall-micros`.

**Space spike during compaction** (STCS): pre-provision 2× expected data size for STCS workloads.

**Compaction backlog**: `rocksdb.num-files-at-level0` > 20 → leveled compaction is behind.

**Bloom filter miss rate**: `rocksdb.bloom-filter-useful` counter — if misses are high, increase bits-per-key or evaluate if the key access pattern generates too many lookups for absent keys.
