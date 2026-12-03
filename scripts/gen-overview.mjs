#!/usr/bin/env node
/**
 * Generates overview.md for every course that doesn't have one.
 * Reads: course.json, modules/*.md (title + first body paragraph), challenges/*.json
 * Run from kube-dojo root: node scripts/gen-overview.mjs
 */
import fs from 'node:fs';
import path from 'node:path';

const COURSES_DIR = path.resolve('courses');

function firstBodyParagraph(file) {
  const lines = fs.readFileSync(file, 'utf8').split('\n');
  let inFence = false;
  let past_title = false;
  const paras = [];
  let current = [];

  for (const line of lines) {
    if (line.startsWith('```')) { inFence = !inFence; continue; }
    if (inFence) continue;
    if (!past_title && line.startsWith('# ')) { past_title = true; continue; }
    if (!past_title) continue;
    if (line.startsWith('#')) break; // stop at next heading

    if (line.trim() === '') {
      if (current.length) { paras.push(current.join(' ')); current = []; }
    } else {
      current.push(line.trim());
    }
    if (paras.length >= 1 && current.length === 0) break;
  }
  if (current.length) paras.push(current.join(' '));
  return paras[0] ?? '';
}

function leadingNum(name) {
  const m = name.match(/^(\d+)/);
  return m ? parseInt(m[1], 10) : 999;
}

for (const entry of fs.readdirSync(COURSES_DIR, { withFileTypes: true })) {
  if (!entry.isDirectory()) continue;
  const dir = path.join(COURSES_DIR, entry.name);
  const metaPath = path.join(dir, 'course.json');
  if (!fs.existsSync(metaPath)) continue;

  const outPath = path.join(dir, 'overview.md');
  if (fs.existsSync(outPath)) {
    console.log(`skip (exists): ${entry.name}`);
    continue;
  }

  const meta = JSON.parse(fs.readFileSync(metaPath, 'utf8'));
  const title = meta.title ?? entry.name;
  const description = meta.description ?? '';
  const estHours = meta.estHours ?? '';
  const difficulty = meta.difficulty ?? '';
  const prereqs = (meta.prereqs ?? []);
  const tags = (meta.tags ?? []).join(', ');

  // Modules
  const modDir = path.join(dir, 'modules');
  const modules = [];
  if (fs.existsSync(modDir)) {
    for (const f of fs.readdirSync(modDir).filter(f => f.endsWith('.md')).sort((a,b) => leadingNum(a)-leadingNum(b))) {
      const file = path.join(modDir, f);
      const content = fs.readFileSync(file, 'utf8');
      const titleMatch = content.match(/^#\s+(.*)/m);
      const moduleTitle = titleMatch ? titleMatch[1].trim() : f.replace(/\.md$/, '').replace(/^\d+[-_]?/, '').replace(/[-_]/g, ' ');
      const summary = firstBodyParagraph(file);
      modules.push({ order: leadingNum(f), title: moduleTitle, summary });
    }
  }

  // Challenges
  const chDir = path.join(dir, 'challenges');
  const challenges = [];
  if (fs.existsSync(chDir)) {
    for (const d of fs.readdirSync(chDir, { withFileTypes: true }).filter(d => d.isDirectory())) {
      const cjPath = path.join(chDir, d.name, 'challenge.json');
      if (!fs.existsSync(cjPath)) continue;
      const cj = JSON.parse(fs.readFileSync(cjPath, 'utf8'));
      challenges.push({
        order: cj.order ?? 999,
        title: cj.title ?? d.name,
        difficulty: cj.difficulty ?? 'Medium',
        points: cj.points ?? 10,
        flagType: cj.flagType ?? 'discovery',
        objective: cj.objective ?? '',
        estMinutes: cj.estMinutes ?? 15,
      });
    }
    challenges.sort((a, b) => a.order - b.order);
  }

  const totalHours = estHours || `${Math.ceil((modules.length * 60 + challenges.length * 25) / 60)}–${Math.ceil((modules.length * 90 + challenges.length * 40) / 60)} h`;

  const lines = [];
  lines.push(`# ${title} — Learning Path & Syllabus`);
  lines.push('');
  lines.push(`> **Difficulty:** ${difficulty}  `);
  if (estHours) lines.push(`> **Estimated time:** ${estHours}  `);
  if (prereqs.length) lines.push(`> **Prerequisites:** ${prereqs.join(', ')}  `);
  if (tags) lines.push(`> **Topics:** ${tags}`);
  lines.push('');
  lines.push('---');
  lines.push('');
  lines.push('## About This Course');
  lines.push('');
  lines.push(description);
  lines.push('');
  lines.push('---');
  lines.push('');
  lines.push('## Modules');
  lines.push('');
  lines.push(`This course has **${modules.length} guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.`);
  lines.push('');
  for (const m of modules) {
    lines.push(`### Module ${String(m.order).padStart(2, '0')}: ${m.title}`);
    lines.push('');
    if (m.summary) lines.push(m.summary);
    lines.push('');
  }
  lines.push('---');
  lines.push('');
  lines.push('## Challenges');
  lines.push('');
  lines.push(`This course has **${challenges.length} hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.`);
  lines.push('');
  lines.push('| # | Challenge | Difficulty | Type | Est. | Points |');
  lines.push('|---|-----------|-----------|------|------|--------|');
  for (const c of challenges) {
    lines.push(`| ${c.order} | ${c.title} | ${c.difficulty} | ${c.flagType} | ${c.estMinutes} min | ${c.points} pts |`);
  }
  lines.push('');
  if (challenges.length > 0) {
    lines.push('### Challenge Objectives');
    lines.push('');
    for (const c of challenges) {
      if (c.objective) lines.push(`**${c.order}. ${c.title}:** ${c.objective}`);
    }
    lines.push('');
  }
  lines.push('---');
  lines.push('');
  lines.push('## Suggested Learning Order');
  lines.push('');
  lines.push('```');
  const path_parts = [];
  for (const m of modules) path_parts.push(`Module ${m.order}: ${m.title}`);
  for (const c of challenges) path_parts.push(`Challenge ${c.order}: ${c.title}`);
  lines.push(path_parts.join('\n  ↓\n'));
  lines.push('```');
  lines.push('');
  lines.push('> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows \"Module X of Y\" so you always know where you are.');
  lines.push('');

  fs.writeFileSync(outPath, lines.join('\n'));
  console.log(`generated: ${entry.name} (${modules.length} mod / ${challenges.length} ch)`);
}

console.log('done');
