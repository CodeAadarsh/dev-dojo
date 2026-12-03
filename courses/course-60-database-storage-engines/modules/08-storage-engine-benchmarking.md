# Module 8 — Storage Engine Benchmarking: sysbench, pgbench, fio, and iostat

## Why Benchmark the Storage Engine?

Application-level metrics (query latency, QPS) are outputs. Storage engine benchmarks measure inputs: raw I/O throughput, write amplification, buffer pool hit rate, compaction overhead. Without these measurements, tuning is guesswork.

A benchmarking methodology has three layers:
1. **I/O layer**: measure what the storage device can sustain (`fio`).
2. **Storage engine layer**: measure what the database engine does with the I/O (`pgbench`, `sysbench`).
3. **System layer**: observe the interaction between engine and OS (`iostat`, `perf`).

## fio: Device Benchmarking

`fio` (Flexible I/O Tester) characterises your storage device before anything else. If the device cannot sustain your required IOPS, no database tuning will help.

### Key Benchmarks

```bash
# Random 4K read IOPS (models point lookups, B-Tree index traversal)
fio --name=rand-read --ioengine=libaio --iodepth=32 \
    --rw=randread --bs=4k --size=10g --numjobs=4 \
    --runtime=60 --time_based --filename=/mnt/nvme/fio-test \
    --output-format=json

# Random 4K write IOPS (models WAL writes, compaction I/O)
fio --name=rand-write --ioengine=libaio --iodepth=32 \
    --rw=randwrite --bs=4k --size=10g --numjobs=4 \
    --runtime=60 --time_based --filename=/mnt/nvme/fio-test

# Sequential write (models SSTable flushing, checkpoint)
fio --name=seq-write --ioengine=libaio --iodepth=4 \
    --rw=write --bs=1m --size=10g --numjobs=1 \
    --runtime=60 --time_based --filename=/mnt/nvme/fio-test
```

What to look for:
- `iops`: raw capability (e.g., NVMe: 500K+ random read IOPS, SATA SSD: 100K).
- `lat`: latency percentiles — `p99` and `p999` are what your database will see under load.
- `bw`: sequential throughput — relevant for compaction and checkpoint.

### Direct vs Buffered I/O

Always benchmark with `--direct=1` (bypasses page cache) to measure the device, not the cache:

```bash
fio --name=direct-read --ioengine=libaio --direct=1 \
    --iodepth=16 --rw=randread --bs=8k --size=4g \
    --numjobs=1 --runtime=30 --time_based
```

## pgbench: PostgreSQL Benchmarking

`pgbench` is the official Postgres benchmark tool. It runs a TPC-B-like workload (account balance updates with concurrent reads).

### Setup

```bash
# Initialise with scale factor 100 (= 10 M accounts, ~1.5 GB)
pgbench -i -s 100 -U postgres mydb

# Run for 60 seconds with 10 clients, 2 worker threads
pgbench -c 10 -j 2 -T 60 -U postgres mydb
```

Output:
```
tps = 1234.56 (including connections establishing)
tps = 1256.78 (excluding connections establishing)
latency average = 7.9 ms
latency stddev = 3.1 ms
```

### Read-Heavy Workload

```bash
# SELECT-only built-in script
pgbench -c 20 -j 4 -T 60 -S -U postgres mydb

# Custom transaction script
cat > /tmp/ro_workload.sql <<'EOF'
\set aid random(1, 100000 * :scale)
SELECT abalance FROM pgbench_accounts WHERE aid = :aid;
EOF
pgbench -c 10 -j 2 -T 60 -f /tmp/ro_workload.sql -U postgres mydb
```

### Measuring Buffer Hit Rate During pgbench

```sql
-- Before test
SELECT blks_hit, blks_read FROM pg_stat_database WHERE datname = 'mydb';

-- Run pgbench

-- After test (compute delta)
SELECT blks_hit, blks_read FROM pg_stat_database WHERE datname = 'mydb';
-- hit_rate = delta_blks_hit / (delta_blks_hit + delta_blks_read)
```

## sysbench: MySQL and LSM Benchmarking

sysbench is more flexible than pgbench and supports MySQL, PostgreSQL, and custom Lua scripts.

```bash
# InnoDB OLTP prepare
sysbench oltp_read_write \
  --db-driver=mysql --mysql-host=127.0.0.1 \
  --mysql-db=test --mysql-user=root \
  --tables=10 --table-size=1000000 \
  prepare

# Run
sysbench oltp_read_write \
  --threads=16 --time=60 \
  --tables=10 --table-size=1000000 \
  --report-interval=10 \
  run
```

For measuring write amplification with sysbench, use `oltp_write_only` and correlate with `iostat` output.

## Measuring Write Amplification

Write amplification is NOT a metric you read from one place — you calculate it from two sources:

**Application writes**: bytes committed by the application = count rows × row size (or use pg_stat_user_tables.n_tup_ins × avg tuple size).

**Device writes**: bytes written to disk = `iostat -x` `kB_wrtn/s` × time.

```bash
# Terminal 1: start iostat monitoring
iostat -x 1 60 /dev/nvme0n1 | awk '/nvme0n1/ {print strftime("%H:%M:%S"), $1, $7, $8}'
# $7 = rkB/s, $8 = wkB/s

# Terminal 2: run your write workload for 60 seconds
pgbench -c 20 -j 4 -T 60 --no-vacuum -U postgres mydb

# Calculate:
# device_writes_KB = sum of wkB/s × seconds
# app_writes_KB = rows_inserted × avg_row_size / 1024
# WA = device_writes_KB / app_writes_KB
```

Typical values:
- Postgres WAL + heap writes: WA ≈ 2–4× for sequential inserts.
- Postgres with many index updates: WA ≈ 5–10×.
- RocksDB leveled compaction: WA ≈ 15–25× under random write load.

## Interpreting iostat During Compaction

```bash
iostat -x 1 -d /dev/nvme0n1
```

Key columns:
- `%util`: device utilisation (0–100%). If > 80%, you are I/O bound.
- `await`: average I/O wait time in ms. Should match fio baseline; spikes indicate queue depth exceeded.
- `r/s`, `w/s`: read and write IOPS. During compaction: `w/s` spikes dramatically.
- `rkB/s`, `wkB/s`: throughput. Watch for `wkB/s` saturation during compaction.
- `svctm`: service time per I/O. If `await >> svctm`, the device queue is backed up.

**Compaction I/O signature**: large spikes in `wkB/s` with stable `rkB/s`, elevated `%util`. If `%util` hits 100%, compaction is starving your write path — the write stall that follows will kill application throughput.

## Benchmarking Checklist

Before tuning any storage engine knob:

1. Run `fio` to establish device IOPS and throughput baseline.
2. Warm up the buffer pool (run workload for 5–10 minutes before measuring).
3. Measure at steady state, not during the initial load phase.
4. Record `iostat` output for the entire test; compaction spikes are transient.
5. Report p50, p95, p99 latency — averages hide compaction pauses.
6. Run 3 identical tests and report the median — first run may hit cold caches.

## Debugging Benchmarking

Benchmarking failures are usually methodology errors — wrong I/O mode, cold cache, or not reaching steady state.

| Symptom | Likely cause | Fix |
|---|---|---|
| fio IOPS much lower than the NVMe spec sheet | Running without `--direct=1`; measuring page cache not the device | Re-run with `--direct=1` and `--ioengine=libaio` |
| pgbench TPS degrades after 10 minutes (not at steady state) | Autovacuum firing mid-test; buffer pool not warm | Warm up for 10 minutes; use `--no-vacuum` for insert-heavy tests |
| Write amplification calculated as < 1× | Filesystem or device-level compression reducing physical writes | Measure on an uncompressed volume; account for compression ratio |
| `iostat %util` at 100% but p99 latency only 5 ms | Device queue depth saturated; increasing iodepth would help | Increase `iodepth` in fio; check NVMe queue depth limits |
| sysbench TPS much higher than pgbench for the same schema | Different transaction shapes and read/write ratios | Normalize by reads/writes per second, not raw TPS; use equivalent workload scripts |
| p99 latency much worse than p50 during pgbench run | Compaction or checkpoint I/O spike during the test window | Report all latency percentiles; run separate read-only and write-only benchmarks |
| Benchmark results not reproducible across runs | First run cold cache; second run hot cache; different system state | Always warm up; run 3 identical tests and take the median; use `--save-baseline` in Criterion |

### Diagnose each

```bash
# Establish storage baseline with direct I/O
fio --name=rand-read --ioengine=libaio --direct=1 --iodepth=32 \
    --rw=randread --bs=4k --size=4g --numjobs=4 --runtime=60 --time_based \
    --filename=/mnt/data/fio-test --output-format=json | jq '.jobs[0].read | {iops, "lat_p99_us": .lat_ns.percentile."99.000000"}'

# Monitor iostat during pgbench to observe checkpoint and compaction spikes
iostat -x 2 120 /dev/nvme0n1 &
pgbench -c 20 -j 4 -T 120 --no-vacuum -U postgres benchdb

# Calculate write amplification
# device_wkB = sum of wkB/s × seconds from iostat
# app_writes_KB = rows_inserted × avg_row_size_bytes / 1024
# WA = device_wkB / app_writes_KB
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the three-layer benchmarking methodology and name the specific tool used at each layer.
2. Explain why `fio --direct=1` gives a more accurate device baseline than buffered I/O mode.
3. Describe step by step how to calculate write amplification from `iostat` output and application-level write counters.
4. State the key `fio` output fields for a point-lookup workload model and explain what each field measures.
5. Explain why running a pgbench test without warm-up gives misleading throughput results.
6. Describe the `iostat` column signature you expect to see during a RocksDB leveled compaction event.
7. Explain why average TPS is an insufficient benchmark metric and name the latency percentiles that matter most for OLTP SLAs.
8. State the purpose of `black_box` in Criterion benchmarks and what happens if you omit it from a pure-compute benchmark.

➡ Next: Challenge 1 — Storage Layer Analysis
