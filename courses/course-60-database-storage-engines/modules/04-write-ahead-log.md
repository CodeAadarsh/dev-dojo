# Module 4 — Write-Ahead Log: Format, Checkpoint, and Crash Recovery

## WAL Purpose and Protocol

The Write-Ahead Log (WAL) is the mechanism by which databases guarantee atomicity and durability (the A and D of ACID) without the cost of synchronously writing every change to its final on-disk location.

The protocol has one rule: **a WAL record describing a change must be flushed to durable storage before the data page it modifies is written to its home location.**

This rule means:
- Writes to the WAL are sequential (append-only), which is fast.
- Writes to data pages are deferred — the buffer pool holds dirty pages in RAM and flushes them lazily (or at checkpoint).
- If the machine crashes, the WAL contains the full history of changes. Recovery replays it.

## WAL Record Format

A WAL record is a variable-length binary entry. PostgreSQL WAL record structure:

```
[ xl_tot_len | xl_xid | xl_prev | xl_info | xl_rmid | body ]
```

- `xl_tot_len`: total record length.
- `xl_xid`: transaction ID.
- `xl_prev`: byte offset of the previous WAL record (enables backward scan during recovery).
- `xl_info` + `xl_rmid`: identifies which resource manager (e.g., Heap, Btree, Transaction, XLOG) handles this record.
- `body`: resource-manager-specific payload (e.g., the diff of a modified page, or just a commit timestamp).

WAL records are grouped into 8 KB WAL pages, then bundled into 16 MB WAL segment files (`000000010000000000000001`, etc.). The filename encodes the timeline and LSN (Log Sequence Number).

**LSN** (Log Sequence Number): a monotonically increasing 64-bit byte offset into the WAL stream. Used as a universal timestamp for ordering events.

## Checkpoint

A **checkpoint** is a point in the WAL where all dirty data pages have been flushed to disk. After a checkpoint, WAL records before the checkpoint's LSN are no longer needed for recovery.

PostgreSQL checkpoint process:
1. The `checkpointer` background process triggers at `checkpoint_timeout` (default 5 min) or when `max_wal_size` (default 1 GB) of WAL has accumulated.
2. It writes all dirty shared_buffers pages to their data files (`fsync()` per file).
3. Writes a `CHECKPOINT` record to WAL with the checkpoint LSN.
4. Updates `pg_control` with the new checkpoint LSN.

On crash recovery, Postgres reads `pg_control` for the last checkpoint LSN and replays WAL from that point forward. The further apart checkpoints are, the more WAL must be replayed on recovery — but frequent checkpoints hurt throughput (lots of `fsync()` calls).

Tuning: `checkpoint_completion_target = 0.9` spreads checkpoint I/O over 90% of the interval between checkpoints, avoiding I/O spikes.

## WAL Archiving

WAL archiving copies completed WAL segment files to an external location (S3, NFS, another server) for:
- **PITR**: point-in-time recovery — restore to any past LSN.
- **Streaming replication**: standbys consume the WAL stream as it is produced.

```
# postgresql.conf
wal_level = replica          # minimum for archiving and replication
archive_mode = on
archive_command = 'cp %p /wal-archive/%f'
```

`%p` = full path to WAL segment, `%f` = filename only.

A WAL segment is archived only after it is complete (16 MB). `archive_timeout` forces a switch at an interval even if the segment is not full — important for reducing RPO (recovery point objective).

## Crash Recovery: Redo vs Undo

### Redo (Postgres)

Postgres uses an **redo-only** recovery model:
1. Find the last checkpoint LSN.
2. Read WAL from that point forward.
3. For each WAL record, check if the referenced page's LSN is older than the record's LSN. If so, re-apply the change.
4. When WAL is exhausted, the database is in a consistent state. No undo step — Postgres MVCC means abandoned transactions left behind dead row versions that VACUUM will clean up later.

### Redo + Undo (InnoDB)

InnoDB uses a **steal + no-force** buffer pool strategy:
- **Steal**: dirty pages can be evicted to disk before the transaction commits (steals pages from the buffer pool for other use).
- **No-force**: dirty pages do not need to be flushed to disk at commit time (the redo log flush is sufficient).

This requires both redo and undo:
1. **Redo phase**: replay the redo log forward, applying all changes (including those from uncommitted transactions — this is intentional).
2. **Undo phase**: roll back transactions that had no COMMIT record by applying undo log entries in reverse order.

The undo log is stored in tablespace files and is also the MVCC version chain. This makes InnoDB undo log much more complex than Postgres's approach of storing old row versions inline in heap pages.

## WAL and Replication

WAL is the foundation of streaming replication. In Postgres:
- Primary streams WAL to standby at the `wal_sender` → `wal_receiver` connection.
- Standby applies WAL records in recovery mode (continuous replay).
- `synchronous_commit = on`: primary waits for standby to confirm WAL receipt before acknowledging commit to client. Zero data loss, higher latency.
- `synchronous_commit = off`: primary acknowledges immediately. Up to `wal_writer_delay` (default 200 ms) of data can be lost on primary crash, but standby is unaffected.
- `synchronous_commit = remote_write`: standby confirms write to OS, not necessarily `fsync()`.

## LSN Tracking and Torn Writes

A **torn write** occurs when the OS writes a 16 KB database page in two 8 KB I/O operations and a crash happens between them. The result is half old data, half new — a corrupt page.

Postgres uses **full-page writes**: on the first modification of a page after a checkpoint, the entire page content is written to WAL. On recovery, the full page is restored before applying the incremental record. Cost: larger WAL (10–30% size increase). Can be disabled (`full_page_writes = off`) only on storage that guarantees atomic writes (some ZFS configurations, some cloud block storage).

InnoDB uses a **doublewrite buffer**: pages are written to a contiguous doublewrite file region before their actual location. If a crash occurs mid-write, InnoDB recovers the page from the doublewrite buffer copy. No WAL full-page writes needed.

## Debugging Write-Ahead Log

WAL failures manifest as slow checkpoints, replication lag, and confusing crash recovery behavior.

| Symptom | Likely cause | Fix |
|---|---|---|
| Checkpoint takes 10+ minutes; I/O spikes during checkpoint | All dirty pages flushed at once; `checkpoint_completion_target` too low | Set `checkpoint_completion_target = 0.9` to spread writes over 90% of the checkpoint interval |
| Replication standby falls far behind primary | WAL generation rate exceeds replication throughput; standby apply lagging | Increase `wal_sender` process count; check standby CPU and I/O; reduce `max_wal_senders` load |
| WAL segment files accumulate and fill disk | `max_wal_size` too high or archive command failing silently | Monitor `pg_wal/` directory size; fix `archive_command`; tune `max_wal_size` |
| Crash recovery takes many minutes to complete | Checkpoints infrequent; large WAL must be replayed | Reduce `checkpoint_timeout` or `max_wal_size`; accept higher checkpoint I/O for faster recovery |
| Synchronous commit causes unacceptable write latency | `synchronous_commit = on` with remote standby over high-latency link | Switch to `synchronous_commit = remote_write` or `local`; document RPO tradeoff |
| `pg_control` corrupted after power failure; database will not start | `full_page_writes = off` on storage without atomic write guarantee | Enable `full_page_writes = on`; use ZFS or cloud block storage with atomic write guarantees |
| InnoDB undo log growing unbounded during long transactions | Long-running transaction holding a read view keeping undo records | Kill the long-running transaction; monitor `information_schema.INNODB_TRX` |

### Diagnose each

```bash
# Check WAL generation rate and checkpoint frequency
psql -c "SELECT checkpoints_timed, checkpoints_req, checkpoint_write_time,
  checkpoint_sync_time, buffers_checkpoint FROM pg_stat_bgwriter;"

# Monitor WAL directory size
du -sh /var/lib/postgresql/*/main/pg_wal/

# Check replication lag
psql -c "SELECT client_addr, state, sent_lsn, write_lsn, flush_lsn, replay_lsn,
  sent_lsn - replay_lsn AS lag_bytes FROM pg_stat_replication;"

# Verify archive command is succeeding
psql -c "SELECT last_archived_wal, last_archive_time, last_failed_wal FROM pg_stat_archiver;"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. State the WAL protocol rule: what must happen before a data page can be written to its home location, and why this rule enables crash recovery.
2. Describe the structure of a PostgreSQL WAL record: list the fields in the header and explain what LSN is.
3. Explain what a WAL checkpoint is, what process triggers it, and what happens to WAL segments before the checkpoint LSN.
4. Walk through crash recovery in PostgreSQL: how it finds the last checkpoint LSN and replays WAL from that point.
5. Explain what `full_page_writes` is, why it exists, and what the tradeoff is in terms of WAL size.
6. Distinguish Postgres's redo-only recovery from InnoDB's redo + undo recovery and explain why each database needs its model.
7. Describe WAL archiving: what it enables (PITR and streaming replication), what `wal_level = replica` controls, and what `archive_timeout` is for.
8. Explain `synchronous_commit = remote_write` vs `on` vs `off` in terms of data durability guarantee and latency tradeoff.

➡ Next: Module 5 — MVCC: Snapshot Isolation, Row Versions, and VACUUM
