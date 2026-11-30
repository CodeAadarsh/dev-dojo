# Challenge 05 — RocksDB Compaction Tuning

## Background

Space amplification (SA) measures how much more disk space the LSM-Tree uses compared to the actual live data size. With size-tiered compaction or large L0 backlogs, SA can exceed 3×. The target for a well-tuned leveled compaction system is SA < 1.5×.

SA = total_bytes_on_disk / bytes_of_live_data

## Setup

Run `setup.sh` to create a configurable LSM simulator at:
`~/.kube-dojo-work/database-storage-engines/05-rocksdb-compaction-tuning/`

The simulator has a default configuration with high space amplification. Your goal is to tune it below 1.5×.

## Your Task

1. Run the default configuration:
   ```bash
   python3 ~/.kube-dojo-work/database-storage-engines/05-rocksdb-compaction-tuning/lsm_tunable.py
   ```
   Note the current space amplification value.

2. Edit the configuration section at the top of `lsm_tunable.py`:
   - `MEMTABLE_CAPACITY`: entries before flush to L0 (range: 5–50)
   - `L0_COMPACT_TRIGGER`: number of L0 files before compaction to L1 (range: 2–8)
   - `L1_MAX_ENTRIES`: maximum entries in L1 before compaction to L2 (range: 20–200)
   - `LEVEL_MULTIPLIER`: ratio of Li+1 size to Li size (range: 4–20)

3. Find a configuration where the final `space_amplification` is **< 1.5**.

4. Write your best achieved SA value to:
   `~/.kube-dojo-work/database-storage-engines/05-rocksdb-compaction-tuning/answers.txt`
   ```
   space_amplification=X.XX
   ```

5. Run `verify.sh` — it will re-run the simulator with your config and check the SA.

## Guidance

- Lower `L0_COMPACT_TRIGGER` forces faster compaction (less L0 accumulation → lower SA).
- Higher `L1_MAX_ENTRIES` allows more data in L1 before compacting to L2 (reduces inter-level duplication during compaction).
- Higher `LEVEL_MULTIPLIER` reduces the number of levels needed (fewer levels → less temporary duplication during compaction).
- Space amplification is lowest just after a full compaction cycle. The simulator reports SA at the end of all insertions.

## Verification

```bash
bash setup.sh
# ... tune lsm_tunable.py ...
python3 ~/.kube-dojo-work/database-storage-engines/05-rocksdb-compaction-tuning/lsm_tunable.py
# ... write answers.txt ...
bash verify.sh
```
