# Module 6 — Buffer Pool Management: LRU, Dirty Pages, and PostgreSQL Tuning

## Why a Buffer Pool?

Random disk I/O is expensive. Even NVMe SSD at 70 µs per random read means that a query touching 10,000 non-cached pages costs 700 ms in I/O alone. The **buffer pool** (called `shared_buffers` in Postgres, **InnoDB buffer pool** in MySQL) keeps frequently accessed data pages in RAM to avoid this.

The buffer pool is a fixed-size shared memory region divided into **frames** of one database page each (8 KB in Postgres). The buffer manager tracks:
- Which disk page (file + page number) each frame holds.
- Whether the frame is **dirty** (modified since last disk write).
- A **pin count** (how many backend processes are currently accessing it).
- Metadata for the replacement policy.

## Page Replacement: LRU and Clock Sweep

When the buffer pool is full and a new page must be loaded, the buffer manager must evict an existing unpinned page. The classic policy is **LRU (Least Recently Used)**: evict the page accessed least recently.

Pure LRU has pathological behaviour on sequential scans: a full-table scan loads every page into the buffer pool, evicting hot pages. The table scan may never be repeated but it destroyed the cache for the rest of the workload. This is called **cache pollution**.

### PostgreSQL Clock Sweep

Postgres uses a **clock sweep** (approximated LRU with low overhead):

Each buffer has a `usage_count` (0–5). When a page is accessed, its `usage_count` is incremented. The clock hand sweeps through buffers in a circular order:
- If `usage_count > 0`: decrement it and move on (this page has been accessed recently, give it another chance).
- If `usage_count == 0`: this buffer is a candidate for eviction.

This avoids the overhead of maintaining an exact LRU list while achieving similar behaviour. The clock hand's position is shared across all backend processes.

### InnoDB LRU with Young/Old Sublists

InnoDB maintains a 3/8 — 5/8 split in its LRU list:
- **Young sublist** (5/8 of pool): recently accessed pages. New pages are inserted here on first access after a re-read.
- **Old sublist** (3/8 of pool): newly loaded pages enter here. If not accessed again within `innodb_old_blocks_time` (default 1000 ms), they are evicted next.

This protects the young sublist from cache pollution: a large table scan loads pages into the old sublist. If the scan touches each page only once and moves on, those pages age out of the old sublist without polluting the young sublist. Only pages accessed twice within the time window are promoted to young.

## Dirty Page Management

A **dirty page** is one that has been modified in the buffer pool but not yet written to its disk location. It must be written before:
- The buffer frame is reused for a different page.
- A checkpoint is recorded (all dirty pages must be flushed).
- The WAL LSN associated with the modification is too far ahead of the last checkpoint (exceeds `max_wal_size`).

### Postgres Background Writer

The `bgwriter` process proactively writes dirty pages to disk so that the clock sweep eviction can find clean frames quickly (a clean eviction is free; a dirty eviction requires a synchronous write which adds latency to the backend that triggered it).

Tuning:
```
bgwriter_lru_maxpages = 100     # max pages bgwriter writes per round
bgwriter_delay = 200ms          # time between rounds
bgwriter_lru_multiplier = 2.0   # scan ahead factor
```

If backends frequently write their own dirty pages on eviction (visible in `pg_stat_bgwriter.buffers_backend`), bgwriter is not keeping up — increase `bgwriter_lru_maxpages`.

## MySQL InnoDB Double-Write Buffer

InnoDB's **doublewrite buffer** is a sequential region in the data file (or a dedicated file in MySQL 8.0.20+) that acts as a staging area for page writes. Before writing a page to its final location, InnoDB writes it to the doublewrite buffer sequentially. If a crash occurs mid-page-write, InnoDB recovers the page from the doublewrite buffer.

This protects against **torn writes** (a 16 KB page written as two 8 KB OS writes where a crash occurs between them). Without the doublewrite buffer, InnoDB would need to write full page images to the redo log (like Postgres's `full_page_writes`), which is more expensive.

Disabling: `innodb_doublewrite = OFF` on storage that guarantees atomic page writes (some SAN/NVMe configurations). This reduces write amplification by ~50% for small page workloads.

## PostgreSQL: shared_buffers and effective_cache_size

### shared_buffers

The actual buffer pool allocation. Rule of thumb: 25% of RAM. Larger is not always better — Postgres also benefits from the OS page cache (a double layer of caching). Allocating 80% to `shared_buffers` starves the OS page cache, hurting sequential scan performance (which bypasses `shared_buffers`).

```
# postgresql.conf
shared_buffers = 4GB          # for a 16 GB RAM server
```

Requires `shmmax` and `shmall` kernel parameters large enough to accommodate this allocation (or use huge pages: `huge_pages = on`).

### effective_cache_size

NOT an allocation — a hint to the query planner about total cached data (shared_buffers + OS page cache). The planner uses it to estimate whether an index scan or sequential scan is cheaper.

If `effective_cache_size` is too low, the planner underestimates caching and may choose sequential scans over index scans for large tables. Set to 50–75% of RAM.

```
effective_cache_size = 12GB   # for a 16 GB RAM server
```

### work_mem

Memory per sort or hash operation within a query. With 10 concurrent connections each running a complex query with 5 sort nodes, Postgres can allocate `10 × 5 × work_mem` simultaneously. Keep `work_mem` low for OLTP (4–16 MB), higher for OLAP (64–256 MB) with explicit session-level overrides.

## Measuring Buffer Pool Effectiveness

```sql
-- Overall hit rate
SELECT
  blks_hit::float / nullif(blks_hit + blks_read, 0) AS buffer_hit_rate
FROM pg_stat_database
WHERE datname = current_database();
```

A hit rate < 0.99 (99%) on OLTP workloads indicates the working set exceeds `shared_buffers`. Target: >99%.

```sql
-- Per-table cache efficiency
SELECT
  relname,
  heap_blks_read,
  heap_blks_hit,
  round(heap_blks_hit::numeric / nullif(heap_blks_hit + heap_blks_read, 0) * 100, 1) AS hit_pct
FROM pg_statio_all_tables
WHERE schemaname = 'public'
ORDER BY heap_blks_read DESC;
```

Tables with low `hit_pct` and high `heap_blks_read` are your cache misses — candidates for index optimisation or `shared_buffers` increase.

## Debugging Buffer Pool Management

Symptoms here manifest as low hit rates, checkpoint I/O spikes, and OOM errors from misconfigured memory.

| Symptom | Likely cause | Fix |
|---|---|---|
| Buffer hit rate < 99% on OLTP workload | Working set exceeds `shared_buffers` | Increase `shared_buffers` up to 25% of RAM |
| `buffers_backend` high in `pg_stat_bgwriter` | bgwriter not keeping up; backends write dirty pages on eviction | Increase `bgwriter_lru_maxpages`; reduce `bgwriter_delay` |
| OOM error after increasing `shared_buffers` | Insufficient `shmmax`/`shmall` kernel parameters | Configure `huge_pages = on` in `postgresql.conf`; set `vm.nr_hugepages` appropriately |
| InnoDB cache contaminated after large table scan | Scan fills the LRU young sublist, evicting hot OLTP pages | Increase `innodb_old_blocks_time`; consider `SQL_NO_CACHE` hint for large batch scans |
| Planner choosing sequential scan over index scan on a medium table | `effective_cache_size` set too low; planner underestimates cached pages | Set `effective_cache_size` to 50–75% of total RAM |
| Checkpoint I/O spikes cause latency spikes every 5 minutes | All dirty pages flushed in one burst at checkpoint time | Set `checkpoint_completion_target = 0.9` to spread writes over 90% of the interval |
| Sort or hash operations spilling to disk under moderate concurrency | `work_mem` too small for the sort node | Increase `work_mem` per session for heavy OLAP queries; keep low for OLTP |

### Diagnose each

```bash
# Check overall buffer pool hit rate
psql -c "SELECT blks_hit::float / nullif(blks_hit + blks_read, 0) AS hit_rate
  FROM pg_stat_database WHERE datname = current_database();"

# Check bgwriter statistics
psql -c "SELECT buffers_clean, buffers_backend, maxwritten_clean, buffers_checkpoint
  FROM pg_stat_bgwriter;"

# Per-table cache efficiency
psql -c "SELECT relname, heap_blks_hit, heap_blks_read,
  round(heap_blks_hit::numeric / nullif(heap_blks_hit + heap_blks_read, 0) * 100, 1) AS hit_pct
  FROM pg_statio_all_tables WHERE schemaname = 'public' ORDER BY heap_blks_read DESC LIMIT 10;"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Explain what the buffer pool is, what a "frame" contains, and why pin counts matter during page eviction.
2. Describe PostgreSQL's clock sweep algorithm: what `usage_count` does, how it differs from pure LRU, and what problem it solves.
3. Explain InnoDB's young/old sublist split and how it protects hot OLTP pages from large sequential scan cache pollution.
4. Describe a dirty page: when it must be flushed to disk and what happens if the buffer manager needs to evict it before the bgwriter has cleaned it.
5. Explain InnoDB's doublewrite buffer and state what problem it solves that Postgres solves differently with `full_page_writes`.
6. Distinguish `shared_buffers` from `effective_cache_size` in PostgreSQL: which one allocates memory and which is a planner hint.
7. Explain the `work_mem` multiplier effect and state why setting it high on an OLTP server can cause OOM errors under concurrent load.
8. Given `buffers_backend` consistently high in `pg_stat_bgwriter`, explain what is happening and name the two parameters to tune.

➡ Next: Module 7 — Compaction Strategies: The RocksDB Tradeoff Triangle
