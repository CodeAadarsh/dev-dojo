import { createClient } from '@libsql/client';
import { drizzle } from 'drizzle-orm/libsql';
import { sqliteTable, text, integer } from 'drizzle-orm/sqlite-core';
import { eq } from 'drizzle-orm';
import path from 'node:path';
import fs from 'node:fs';

export const progress = sqliteTable('progress', {
  challengeId: text('challenge_id').primaryKey(),
  courseId: text('course_id').notNull(),
  solved: integer('solved').notNull().default(0),
  attempts: integer('attempts').notNull().default(0),
  solvedAt: text('solved_at'),
});

export const submissions = sqliteTable('submissions', {
  id: integer('id').primaryKey({ autoIncrement: true }),
  courseId: text('course_id').notNull(),
  challengeId: text('challenge_id').notNull(),
  correct: integer('correct').notNull(),
  createdAt: text('created_at').notNull(),
});

type Db = ReturnType<typeof drizzle>;

let _db: Db | null = null;
let _initPromise: Promise<Db> | null = null;

async function ensureDb(): Promise<Db> {
  if (_db) return _db;
  if (!_initPromise) {
    _initPromise = (async () => {
      // Vercel: process.cwd() is read-only /var/task; use /tmp instead.
      const dataDir = process.env.VERCEL ? '/tmp' : path.join(process.cwd(), '.data');
      fs.mkdirSync(dataDir, { recursive: true });
      // Normalize to forward slashes for the file: URL (required on Windows)
      const dbPath = path.join(dataDir, 'dojo.db').split(path.sep).join('/');
      const client = createClient({ url: `file:${dbPath}` });
      // Pragmas cannot run inside a transaction — execute them first, separately
      await client.execute('PRAGMA journal_mode = WAL');
      await client.execute('PRAGMA busy_timeout = 5000');
      await client.batch(
        [
          `CREATE TABLE IF NOT EXISTS progress (
            challenge_id TEXT PRIMARY KEY,
            course_id    TEXT NOT NULL,
            solved       INTEGER NOT NULL DEFAULT 0,
            attempts     INTEGER NOT NULL DEFAULT 0,
            solved_at    TEXT
          )`,
          `CREATE TABLE IF NOT EXISTS submissions (
            id           INTEGER PRIMARY KEY AUTOINCREMENT,
            course_id    TEXT NOT NULL,
            challenge_id TEXT NOT NULL,
            correct      INTEGER NOT NULL,
            created_at   TEXT NOT NULL
          )`,
        ],
        'write',
      );
      _db = drizzle(client, { schema: { progress, submissions } });
      return _db;
    })();
  }
  return _initPromise;
}

export function challengeKey(courseId: string, slug: string): string {
  return `${courseId}:${slug}`;
}

export async function getSolvedMap(): Promise<Record<string, boolean>> {
  const db = await ensureDb();
  const rows = await db.select().from(progress).where(eq(progress.solved, 1)).all();
  const map: Record<string, boolean> = {};
  for (const r of rows) map[r.challengeId] = true;
  return map;
}

export async function isSolved(challengeId: string): Promise<boolean> {
  const db = await ensureDb();
  const row = await db.select().from(progress).where(eq(progress.challengeId, challengeId)).get();
  return !!row && row.solved === 1;
}

export async function recordAttempt(
  courseId: string,
  challengeId: string,
  correct: boolean,
): Promise<void> {
  const db = await ensureDb();
  const now = new Date().toISOString();
  await db
    .insert(submissions)
    .values({ courseId, challengeId, correct: correct ? 1 : 0, createdAt: now })
    .run();

  const existing = await db
    .select()
    .from(progress)
    .where(eq(progress.challengeId, challengeId))
    .get();

  if (existing) {
    const nowSolved = existing.solved === 1 || correct;
    await db
      .update(progress)
      .set({
        attempts: existing.attempts + 1,
        solved: nowSolved ? 1 : 0,
        solvedAt: existing.solvedAt ?? (correct ? now : null),
      })
      .where(eq(progress.challengeId, challengeId))
      .run();
  } else {
    await db
      .insert(progress)
      .values({
        challengeId,
        courseId,
        attempts: 1,
        solved: correct ? 1 : 0,
        solvedAt: correct ? now : null,
      })
      .run();
  }
}
