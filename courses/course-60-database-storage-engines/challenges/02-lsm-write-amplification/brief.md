# Challenge 02 — LSM Write Amplification

## Background

Write amplification (WA) is the ratio of bytes written to storage per byte written by the application. For an LSM-Tree with leveled compaction, every key is rewritten each time it moves from one level to the next during compaction. Measuring WA precisely tells you how much SSD wear and I/O bandwidth your write workload actually consumes.

## Setup

Run `setup.sh` to create an LSM simulator at `~/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification/`.

The simulator models an LSM-Tree with:
- Memtable capacity: 10 entries (flush to L0 when full)
- L0 max files: 4 (compact to L1 when L0 has 4 files)
- L1 max size: 40 entries
- Level multiplier: 10

It tracks two counters:
- `app_bytes_written`: total bytes the application wrote (each key-value pair = 16 bytes)
- `storage_bytes_written`: total bytes written to SSTable files, including compaction rewrites

## Your Task

1. Run the simulator driver: `python3 ~/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification/lsm_driver.py`
2. The driver inserts 200 key-value pairs with random keys.
3. At the end it prints `app_bytes` and `storage_bytes`.
4. Calculate: `write_amplification = storage_bytes / app_bytes`
5. Round to one decimal place.
6. Write your answer to `~/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification/answers.txt`:

```
write_amplification=X.Y
```

Then run `verify.sh`.

## Hints

- Each key-value pair is 16 bytes (8-byte key + 8-byte value).
- Every SSTable write (flush + compaction rewrites) adds to `storage_bytes_written`.
- The WA for leveled compaction with 2 levels and multiplier 10 should be in the range 5–20.
- Run the driver multiple times — with random keys, compaction patterns vary. Use the printed values, not a theoretical estimate.

## Verification

```bash
bash ~/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification/setup.sh
python3 ~/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification/lsm_driver.py
# write your answers.txt with the printed values
bash verify.sh
```
