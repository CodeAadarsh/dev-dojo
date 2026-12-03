# Module 2 — B-Tree Internals: Structure, Splits, and Index Scans

## What Is a B-Tree?

A B-Tree is a self-balancing search tree where every node can hold multiple keys and multiple child pointers. The defining property: all leaf nodes are at the same depth. This guarantees O(log N) search, insert, and delete for N keys regardless of data distribution.

Databases almost universally use **B+Trees** (a variant), not pure B-Trees. The distinction:
- In a B-Tree, any node (internal or leaf) may hold key-value pairs.
- In a B+Tree, only **leaf nodes** hold key-value pairs. Internal nodes hold only keys and child pointers. All leaves are linked in a doubly-linked list.

The linked leaf list is what makes B+Tree range scans efficient: after finding the start key, the database scans forward through leaf pointers in sequential I/O.

## Node Structure

A B+Tree node maps directly to a **database page** (4 KB in MySQL InnoDB, 8 KB in PostgreSQL by default). Inside a leaf page:

```
[ page header | slot array → | ← row data | free space | special area ]
```

- **Page header**: LSN (log sequence number), page type, item count, free-space offset.
- **Slot array**: array of `(offset, length)` pairs pointing into the row data area. Sorted by key — allows binary search within the page.
- **Row data**: heap-style, variable-length. Grows from the bottom of the page upward.
- **Special area** (PostgreSQL): right-sibling pointer for leaf-level linked list.

The order of a B-Tree node (maximum number of children) is determined by the page size and the size of keys + pointers.

## Page Splits

When an insert would overflow a page, the database performs a **page split**:

1. Allocate a new page.
2. Move approximately half the entries to the new page.
3. Insert a separator key into the parent node pointing to the new page.
4. If the parent also overflows, the split propagates upward — potentially to the root.

A root split creates a new root, increasing tree height by 1. This is the only way B-Tree height grows.

### Fill Factor

The **fill factor** controls how full a page is packed during initial build or bulk load. PostgreSQL default: 100% for heap, 90% for B-Tree indexes (`fillfactor = 90`).

Leaving 10% free means subsequent inserts can land on existing pages without splitting. This reduces split frequency and improves insert performance on a heavily-updated table, at the cost of slightly more space.

For a table that is append-only (time-series, immutable logs), `fillfactor = 100` is optimal — no updates will ever need the slack space.

## B+Tree vs B-Tree: Why Databases Use B+Tree

| Property | B-Tree | B+Tree |
|---|---|---|
| Data in internal nodes | Yes | No |
| Range scan performance | Poor (inorder traversal) | Excellent (follow leaf list) |
| Space utilisation per internal node | Lower (kv pairs compete with pointers) | Higher (more pointers per internal node) |
| Height for same N | Slightly lower | Slightly higher |

The range scan advantage dominates for SQL workloads. `WHERE created_at BETWEEN '2024-01-01' AND '2024-01-31'` hits a leaf node, then follows sibling pointers — no backtracking through internal nodes.

## Clustered vs Non-Clustered Indexes

A **clustered index** stores the actual row data in the leaf pages of the B+Tree. The table IS the index. Only one clustered index per table (because physical row ordering can only be one way).

- **MySQL InnoDB**: always has a clustered index on the primary key. If you define no PK, InnoDB creates a hidden 6-byte row ID column.
- **PostgreSQL**: heap tables are not physically clustered by default. The `CLUSTER` command physically reorders a table, but it is a one-time operation (not maintained). PostgreSQL heap tables + separate index trees is non-clustered.

A **non-clustered (secondary) index** stores `(indexed_column_value, primary_key_value)` in its leaves. To fetch the full row, the engine must do a **heap lookup** (or in InnoDB, traverse the clustered index with the PK value). This is a **double lookup**.

**Index-only scans** avoid the double lookup: if all columns required by a query appear in the index (a **covering index**), the engine never touches the heap. PostgreSQL additionally checks the **visibility map** — a page is heap-visible only if it has been vacuumed. Until then, Postgres still fetches the heap page to verify the tuple is visible to the current snapshot.

## Range Scan Mechanics

```sql
SELECT id, email FROM users WHERE created_at BETWEEN '2024-01-01' AND '2024-01-31';
```

With an index on `(created_at, id, email)`:
1. B+Tree descend to leaf node containing `2024-01-01`.
2. Sequential scan of leaf pages (each is a contiguous disk page) until past `2024-01-31`.
3. If covering index: return columns directly. No heap access.

Without the index:
1. Sequential scan of the entire heap.
2. CPU-filter each row.

For a 100 M row table, the covering index reduces I/O from gigabytes to kilobytes.

## Practical B-Tree Interview Points

- **Why B-Tree over hash index?** B-Tree supports range queries and `ORDER BY` pushdown. Hash indexes only support equality.
- **Why is a wide primary key bad in InnoDB?** Every secondary index stores the PK value in its leaves. A UUID PK (16 bytes) vs integer PK (4 bytes) = 4× leaf storage, more cache pressure.
- **Why does random insert order fragment the tree?** Inserts into the middle of the key space cause mid-page splits, leaving pages ~50% full. Sequential inserts (auto-increment PK) fill pages to `fillfactor` before splitting.
- **Write amplification from splits**: a single key insert may trigger a page split, dirtying 2–3 pages and generating WAL records for each. Under heavy random write load, this amplification is significant.

## Debugging B-Tree Indexes

Symptoms in this module arise from split fragmentation, planner misconfiguration, and double-lookup overhead.

| Symptom | Likely cause | Fix |
|---|---|---|
| Index scan slower than sequential scan on a large range | High selectivity negated by random page cost; index not covering | Tune `random_page_cost` to storage type (1.1 SSD, 4.0 HDD); create covering index |
| INSERT throughput degrades over time under random keys | Page fragmentation from mid-range splits leaving pages ~50% full | Use sequential PK (`BIGSERIAL`); rebuild with `REINDEX CONCURRENTLY` |
| Secondary index queries slow on InnoDB | Double lookup: secondary leaf → clustered index by PK | Create covering index with all queried columns to avoid heap lookup |
| Index-only scan not chosen despite covering index | Visibility map not updated; Postgres falls back to heap check | Run `VACUUM` on the table to mark pages as all-visible |
| `EXPLAIN` shows bitmap heap scan when index scan expected | High row count returned; planner estimates random I/O cost too high | Lower `random_page_cost`; verify table statistics are current with `ANALYZE` |
| UUID primary key causing high index storage and slow inserts | Each secondary index stores 16-byte UUID vs 4-byte int PK | Migrate to `BIGSERIAL` or ordered UUID (UUIDv7) |
| Root split keeps increasing tree height unexpectedly | Bulk insert with random keys causing cascading splits all the way up | Pre-sort data before bulk load; monitor `pgstatindex` for fragmentation |

### Diagnose each

```bash
# Check index usage and scan counts
psql -c "SELECT schemaname, tablename, indexname, idx_scan, idx_tup_read
  FROM pg_stat_user_indexes ORDER BY idx_scan DESC LIMIT 20;"

# Measure index bloat
psql -c "SELECT * FROM pgstatindex('my_index_name');"

# Check table visibility map status (index-only scan eligibility)
psql -c "SELECT relname, n_live_tup, n_dead_tup, last_vacuum
  FROM pg_stat_user_tables WHERE relname = 'your_table';"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the two properties that distinguish a B+Tree from a B-Tree and explain why the linked leaf list makes range scans efficient.
2. Describe the layout inside a PostgreSQL B+Tree leaf page: what the page header, slot array, row data, and special area each contain.
3. Walk through a page split: which pages are dirtied, where the separator key goes, and what triggers a root split.
4. Explain why InnoDB always has a clustered index and what happens internally when you define no primary key.
5. Describe the double-lookup problem for InnoDB secondary indexes and state precisely when an index-only scan avoids it.
6. Explain why inserting UUIDs as a primary key leads to higher write amplification than a sequential integer key.
7. State what `fillfactor = 90` on a PostgreSQL index does and name the workload type where leaving slack space helps most.
8. Given `EXPLAIN` output showing a sequential scan on a table with a matching index, list three planner reasons it might still prefer the sequential scan.

➡ Next: Module 3 — LSM-Tree & RocksDB: Write-Optimised Storage
