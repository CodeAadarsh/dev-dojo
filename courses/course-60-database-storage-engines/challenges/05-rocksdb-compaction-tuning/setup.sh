#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/05-rocksdb-compaction-tuning"
mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/lsm_tunable.py" << 'PYEOF'
"""
Tunable LSM-Tree simulator for space amplification experiments.

L0 files are stored as LISTS of (key, seq, value) tuples — L0 is NOT key-disjoint,
so the same key can appear in multiple L0 SSTables simultaneously (exactly like RocksDB).
L1+ are dicts (key-disjoint after compaction).

Space amplification = total_bytes_on_disk / bytes_of_live_data
  total_bytes_on_disk = all entries across ALL levels, including duplicate L0 copies
  bytes_of_live_data  = unique key count × RECORD_SIZE

Edit the CONFIG section below to reduce peak_sa below 1.5.
"""

import random

# ============================================================
# CONFIG — tune these values to reduce space amplification
# Default values are intentionally poorly tuned (SA >> 1.5).
# Your goal: get peak_space_amplification below 1.5.
# ============================================================
MEMTABLE_CAPACITY  = 5    # entries before flush to L0  (range: 5–50)
L0_COMPACT_TRIGGER = 8    # L0 files before compact→L1  (range: 2–8)
L1_MAX_ENTRIES     = 20   # L1 max before compact→L2    (range: 20–200)
LEVEL_MULTIPLIER   = 2    # size ratio Li+1 / Li        (range: 2–20)
# ============================================================

RECORD_SIZE  = 16
NUM_RECORDS  = 400
RANDOM_SEED  = 7
KEY_SPACE    = 50   # 50 unique keys → frequent overwrites → SA amplification visible


class TunableLSM:
    def __init__(self):
        self.memtable = {}      # key → (seq, value)
        self.seq = 0
        self.l0_files = []      # list of sorted lists [(key, seq, val), ...]
        self.l1 = {}            # key → (seq, value)   key-disjoint
        self.l2 = {}
        self.l3 = {}
        self.peak_sa = 1.0

    def put(self, key, value):
        self.seq += 1
        self.memtable[key] = (self.seq, value)
        if len(self.memtable) >= MEMTABLE_CAPACITY:
            self._flush()

    def _flush(self):
        if not self.memtable:
            return
        sst = sorted([(k, s, v) for k, (s, v) in self.memtable.items()])
        self.memtable = {}
        self.l0_files.append(sst)
        self._track_sa()
        if len(self.l0_files) >= L0_COMPACT_TRIGGER:
            self._compact_l0_l1()

    def _compact_l0_l1(self):
        merged = dict(self.l1)
        for sst in self.l0_files:
            for k, s, v in sst:
                if k not in merged or merged[k][0] < s:
                    merged[k] = (s, v)
        self.l0_files = []
        self.l1 = merged
        self._track_sa()
        if len(self.l1) > L1_MAX_ENTRIES:
            self._compact_l1_l2()

    def _compact_l1_l2(self):
        merged = dict(self.l2)
        for k, (s, v) in self.l1.items():
            if k not in merged or merged[k][0] < s:
                merged[k] = (s, v)
        self.l1 = {}
        self.l2 = merged
        self._track_sa()
        if len(self.l2) > L1_MAX_ENTRIES * LEVEL_MULTIPLIER:
            self._compact_l2_l3()

    def _compact_l2_l3(self):
        merged = dict(self.l3)
        for k, (s, v) in self.l2.items():
            if k not in merged or merged[k][0] < s:
                merged[k] = (s, v)
        self.l2 = {}
        self.l3 = merged
        self._track_sa()

    def _total_bytes(self):
        total = len(self.memtable) * RECORD_SIZE
        for sst in self.l0_files:
            total += len(sst) * RECORD_SIZE
        total += len(self.l1) * RECORD_SIZE
        total += len(self.l2) * RECORD_SIZE
        total += len(self.l3) * RECORD_SIZE
        return total

    def _live_bytes(self):
        all_keys = set(self.memtable.keys())
        for sst in self.l0_files:
            for k, _, _ in sst:
                all_keys.add(k)
        all_keys.update(self.l1.keys())
        all_keys.update(self.l2.keys())
        all_keys.update(self.l3.keys())
        return len(all_keys) * RECORD_SIZE

    def _track_sa(self):
        live = self._live_bytes()
        if live == 0:
            return
        sa = round(self._total_bytes() / live, 2)
        if sa > self.peak_sa:
            self.peak_sa = sa

    def final_sa(self):
        live = self._live_bytes()
        if live == 0:
            return 1.0
        return round(self._total_bytes() / live, 2)


if __name__ == "__main__":
    random.seed(RANDOM_SEED)
    sim = TunableLSM()

    for _ in range(NUM_RECORDS):
        k = random.randint(1, KEY_SPACE)
        v = random.randint(0, 1_000_000)
        sim.put(k, v)

    psa = sim.peak_sa
    fsa = sim.final_sa()
    live  = sim._live_bytes()
    total = sim._total_bytes()

    print(f"Config: MEMTABLE={MEMTABLE_CAPACITY} L0_TRIGGER={L0_COMPACT_TRIGGER} L1_MAX={L1_MAX_ENTRIES} MULTIPLIER={LEVEL_MULTIPLIER}")
    print(f"live_bytes           = {live}")
    print(f"current_total_bytes  = {total}")
    print(f"current_sa           = {fsa}")
    print(f"peak_space_amplification = {psa}")
    if psa < 1.5:
        print("TARGET MET: peak_space_amplification < 1.5")
        print(f"\nWrite your answers.txt:")
        print(f"  echo 'space_amplification={psa}' > ~/.kube-dojo-work/database-storage-engines/05-rocksdb-compaction-tuning/answers.txt")
    else:
        print(f"NOT YET: peak_sa={psa} — target is < 1.5. Try tuning the CONFIG section.")
PYEOF

echo "==> Tunable LSM simulator created at $WORK_DIR/lsm_tunable.py"
echo ""
echo "Run the simulator:"
echo "  python3 $WORK_DIR/lsm_tunable.py"
echo ""
echo "Edit the CONFIG section in lsm_tunable.py to reduce space_amplification below 1.5"
