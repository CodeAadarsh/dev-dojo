#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification"
mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/lsm_sim.py" << 'PYEOF'
"""
LSM-Tree simulator with leveled compaction.
Tracks app_bytes_written and storage_bytes_written to compute write amplification.
"""

import random

RECORD_SIZE = 16          # bytes per key-value pair
MEMTABLE_CAPACITY = 10    # records before flush
L0_MAX_FILES = 4          # L0 files before compaction to L1
L1_MAX_ENTRIES = 40       # L1 max entries before compaction to L2


class LSMSimulator:
    def __init__(self):
        self.memtable = {}
        self.l0_files = []     # list of dicts {key: value}
        self.l1_file = {}      # merged, key-disjoint
        self.l2_file = {}

        self.app_bytes_written = 0
        self.storage_bytes_written = 0
        self._compaction_log = []

    def put(self, key, value):
        self.app_bytes_written += RECORD_SIZE
        self.memtable[key] = value

        if len(self.memtable) >= MEMTABLE_CAPACITY:
            self._flush_memtable()

    def _flush_memtable(self):
        if not self.memtable:
            return
        sstable = dict(self.memtable)
        bytes_written = len(sstable) * RECORD_SIZE
        self.storage_bytes_written += bytes_written
        self._compaction_log.append(("flush_to_L0", len(sstable), bytes_written))
        self.l0_files.append(sstable)
        self.memtable = {}

        if len(self.l0_files) >= L0_MAX_FILES:
            self._compact_l0_to_l1()

    def _compact_l0_to_l1(self):
        merged = dict(self.l1_file)
        for f in self.l0_files:
            merged.update(f)

        bytes_written = len(merged) * RECORD_SIZE
        self.storage_bytes_written += bytes_written
        self._compaction_log.append(("compact_L0_to_L1", len(merged), bytes_written))

        self.l1_file = merged
        self.l0_files = []

        if len(self.l1_file) > L1_MAX_ENTRIES:
            self._compact_l1_to_l2()

    def _compact_l1_to_l2(self):
        merged = dict(self.l2_file)
        merged.update(self.l1_file)

        bytes_written = len(merged) * RECORD_SIZE
        self.storage_bytes_written += bytes_written
        self._compaction_log.append(("compact_L1_to_L2", len(merged), bytes_written))

        self.l2_file = merged
        self.l1_file = {}

    def flush_all(self):
        if self.memtable:
            self._flush_memtable()
        while len(self.l0_files) > 0:
            self._compact_l0_to_l1()

    def write_amplification(self):
        if self.app_bytes_written == 0:
            return 0.0
        return self.storage_bytes_written / self.app_bytes_written

    def stats(self):
        return {
            "app_bytes": self.app_bytes_written,
            "storage_bytes": self.storage_bytes_written,
            "write_amplification": round(self.write_amplification(), 1),
            "compaction_events": len(self._compaction_log),
        }
PYEOF

cat > "$WORK_DIR/lsm_driver.py" << 'PYEOF'
import sys
sys.path.insert(0, __file__.rsplit("/", 1)[0])
import random
from lsm_sim import LSMSimulator

random.seed(42)
sim = LSMSimulator()

NUM_RECORDS = 200
print(f"Inserting {NUM_RECORDS} records with random keys...")

for _ in range(NUM_RECORDS):
    key = random.randint(1, 10000)
    value = random.randint(1, 1000000)
    sim.put(key, value)

sim.flush_all()

s = sim.stats()
print(f"\nResults:")
print(f"  app_bytes       = {s['app_bytes']}")
print(f"  storage_bytes   = {s['storage_bytes']}")
print(f"  compaction_events = {s['compaction_events']}")
print(f"\n  write_amplification = {s['app_bytes']} -> {s['storage_bytes']} -> WA={s['write_amplification']}")
print(f"\nWrite your answers.txt:")
print(f"  echo 'write_amplification={s['write_amplification']}' > ~/.kube-dojo-work/database-storage-engines/02-lsm-write-amplification/answers.txt")
PYEOF

echo "==> LSM simulator created at $WORK_DIR"
echo ""
echo "Run the driver:"
echo "  python3 $WORK_DIR/lsm_driver.py"
