# CLAUDE.md — kube-dojo Contributor Guide for Claude

This file tells Claude Code exactly how to build and add content to this repo. Read it before touching any course files. Everything here comes from real experience: the patterns that work, the pitfalls that burned previous sessions, and the exact commands to use.

---

## Project Layout

```
kube-dojo/
├── courses/              ← all course content (auto-discovered by the platform)
│   └── course-NN-slug/
│       ├── course.json   ← course metadata (required)
│       ├── overview.md   ← generated syllabus index (run scripts/gen-overview.mjs)
│       ├── modules/
│       │   ├── 01-topic.md
│       │   └── 02-topic.md
│       └── challenges/
│           └── 01-slug/
│               ├── challenge.json  (required)
│               ├── brief.md        (required)
│               ├── flag.sha256     (required — 64-char lowercase hex, NO trailing newline)
│               ├── setup.sh
│               ├── verify.sh       (verifier challenges only)
│               ├── solution.md
│               └── hints.json
├── platform/             ← Next.js web app (read-only content consumer)
├── lab/                  ← Docker + ttyd browser terminal feature
├── scripts/
│   └── gen-overview.mjs  ← regenerates overview.md for all courses
├── CONTENT_SPEC.md       ← the authoritative contract for content files
└── ROADMAP.md            ← live status table (update after adding courses)
```

The platform auto-discovers content at request time — adding a course requires zero code changes. The only code changes needed are for new platform features.

---

## Adding New Courses — Step by Step

### 1. Plan the course

Before writing anything, decide:
- **Course number** (`NN`): check `ROADMAP.md` for the next available number; look for gaps (some numbers are intentionally skipped)
- **Slug**: lowercase, hyphenated, unique across all courses
- **Module count**: 7–12 modules is the sweet spot
- **Challenge count**: 6–12 challenges; at least 2 difficulty levels (Easy/Medium + Hard/Insane)
- **flagType mix**: aim for ~60% `verifier`, ~40% `discovery`

Audience: intermediate-to-advanced engineers who run Kubernetes at work. Skip "what is a pod."

### 2. Create course.json

```json
{
  "id": "course-NN-slug",
  "slug": "slug",
  "title": "Human Readable Title",
  "order": NN,
  "status": "available",
  "difficulty": "Advanced",
  "estHours": "12–16 h",
  "prereqs": ["Course 01 or equivalent", "kubectl fluency"],
  "tags": ["tag1", "tag2"],
  "description": "One tight paragraph. What the learner will be able to DO after this course. Mention the key technologies and the depth of treatment. No fluff."
}
```

`id` must exactly match the directory name.

### 3. Write modules

Each module file: `modules/NN-topic-slug.md`

**Required structure:**

```markdown
# Module Title — Subtitle that Names the Skill

[2–4 paragraphs of deep technical content. No "what is X" basics — go where it actually gets hard.]

## [Section heading]

[Technical content, tables, code blocks...]

---

## Debugging [topic name]

[One sentence explaining what this section covers.]

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| `kubectl get X` shows Y | Cause | Command or action |
| ... | ... | ... |

### Diagnose each — the exact commands

[1–2 subsections with actual commands for the most important failure modes]

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. [Specific, testable question about this module's content]
2. [Another question]
3–9. [7–9 total questions]

➡ Next up: **Module NN+1 title** — one sentence on what comes next.
```

**Rules:**
- Every module MUST have `## Debugging` and `## Checkpoint` sections
- Checkpoint questions must be specific and testable — not "understand X" but "explain the difference between X and Y" or "name the flag that controls Z"
- Debugging table: 5–8 rows covering real failure modes you'd actually hit
- The ➡ line on the last module points to the first challenge

### 4. Write challenges

Each challenge directory: `challenges/NN-slug/`

#### challenge.json

```json
{
  "slug": "NN-slug",
  "title": "Human Readable Title",
  "order": NN,
  "difficulty": "Hard",
  "flagType": "verifier",
  "points": 100,
  "estMinutes": 45,
  "tags": ["relevant", "tags"],
  "objective": "One sentence: what the learner proves by solving this challenge."
}
```

Difficulty → points guide:
- Easy: 15–25 pts, 10–20 min
- Medium: 50–75 pts, 20–35 min
- Hard: 100 pts, 35–60 min
- Insane: 150–200 pts, 60–90 min

#### Generating flag.sha256 (CRITICAL — read carefully)

```bash
printf '%s' 'KUBE{your_flag_token}' | shasum -a 256 | awk '{print $1}' > flag.sha256
```

**Rules:**
- Use `printf '%s'` — never `echo` (echo adds a trailing newline which changes the hash)
- Flag format: `KUBE{lower_snake_case_meaningful_token}` — make it read like the lesson
- The hash file must be exactly 64 hex characters with NO trailing newline
- Never commit the plaintext flag anywhere except inside `setup.sh` (for discovery) or `verify.sh` (for verifiers)

**Verify the hash is correct:**
```bash
wc -c flag.sha256   # must be exactly 64
xxd flag.sha256 | grep -c "0a"  # must be 0 (no newline byte)
```

#### setup.sh template

```bash
#!/usr/bin/env bash
set -euo pipefail

NS=dojo-topic-name   # always dojo-* prefix

if ! kubectl config current-context 2>/dev/null | grep -q kind-dojo; then
  echo "⚠  Current kube-context is not 'kind-dojo'. Targeting current context anyway."
fi

# Idempotent namespace creation
kubectl create namespace "$NS" --dry-run=client -o yaml | kubectl apply -f -

# Plant scenario (use kubectl apply, not create — idempotent)
cat <<'YAML' | kubectl apply -f -
apiVersion: apps/v1
kind: Deployment
# ...pin ALL image tags — never :latest
# image: nginx:1.27-alpine
YAML

echo "Setup complete. Enter the dojo:"
echo "  kubectl -n $NS get pods"
```

**Rules:**
- `#!/usr/bin/env bash` shebang
- `set -euo pipefail` immediately after shebang
- Namespace: always `dojo-*` — learner can `kubectl get ns | grep dojo-` to see all lab state
- Idempotent: re-running must be safe (`kubectl apply`, dry-run pattern for namespaces)
- **Pin image tags**: `nginx:1.27-alpine` not `nginx:latest`
- **Embedding C/multi-line code**: do NOT use `bash -c "cat > /file << 'DELIM'\n...\nDELIM"` — the `(` characters in C code confuse `bash -n`. Use `mktemp` + `docker cp` instead:

```bash
_TMP=$(mktemp)
cat > "$_TMP" << 'CEOF'
// C or any file content here
// parentheses and braces are fine
CEOF
docker cp "$_TMP" "$CONTAINER":/path/to/file
rm -f "$_TMP"
```

#### verify.sh template (verifier challenges only)

```bash
#!/usr/bin/env bash
set -uo pipefail

NS=dojo-topic-name
FLAG='KUBE{your_flag_token}'

fail() { echo "✗ $1"; exit 1; }

# Check preconditions
kubectl get ns "$NS" >/dev/null 2>&1 || fail "namespace '$NS' missing — run setup.sh first"

# Check each condition
VALUE=$(kubectl -n "$NS" get deploy web -o jsonpath='{.spec.replicas}' 2>/dev/null)
[ "${VALUE:-0}" -ge 3 ] || fail "need >= 3 replicas (got: ${VALUE:-none})"

# ... more checks ...

echo "✓ All checks passed."
echo
echo "Submit this flag:"
echo "    $FLAG"
```

**Rules:**
- `set -uo pipefail` (NOT `set -e` — use `fail()` for controlled exits)
- `fail()` helper that exits 1 with a message
- **No `jq`** — not guaranteed installed; use `-o jsonpath` or `-o yaml | grep`
- Only `kubectl` + standard POSIX tools (`grep`, `awk`, `cut`, `wc`, `test`)
- Print all passing checks before the flag — gives learner confidence
- The flag in verify.sh must exactly match the one used to generate flag.sha256

#### hints.json

```json
[
  "Least-revealing hint — points toward the right tool or concept.",
  "Medium hint — narrows the approach significantly.",
  "Most-revealing — names the exact field/command but doesn't hand over the full solution."
]
```

#### brief.md

```markdown
## The Situation

[2–3 sentences: real-world framing. An incident, a ticket, a code review comment.]

## Your Mission

[Exact target state. For verifier challenges: list every condition verify.sh checks.]

## Background

[Why this matters. The concept that makes this challenge deep.]

## Resources

- `kubectl -n NAMESPACE get X` — start here
- Official docs link if relevant
```

#### solution.md

Full walkthrough: exact YAML, exact commands, explanation of WHY each piece is correct. Add the attacker's view or hardening note where relevant.

---

## Running the Integrity Sweep

After creating or modifying courses, always verify:

```bash
cd /path/to/kube-dojo

# 1. Required files present in every challenge
find courses -name "challenge.json" | while read f; do
  dir=$(dirname "$f")
  for required in brief.md flag.sha256; do
    [ -f "$dir/$required" ] || echo "MISSING $required in $dir"
  done
done

# 2. Flag hash integrity (64 chars, no trailing newline)
find courses -name "flag.sha256" | while read f; do
  len=$(wc -c < "$f")
  [ "$len" -eq 64 ] || echo "BAD hash ($len chars): $f"
done

# 3. Script syntax check
find courses -name "*.sh" | while read f; do
  bash -n "$f" 2>/dev/null || echo "SYNTAX ERROR: $f"
done

# 4. Module sections
find courses -name "*.md" -path "*/modules/*" | while read f; do
  grep -q "## Checkpoint" "$f" || echo "MISSING Checkpoint: $f"
  grep -q "## Debugging" "$f" || echo "MISSING Debugging: $f"
done
```

---

## Fan-Out Pattern for Adding Multiple Courses

When adding 5+ courses, fan out parallel agents for efficiency. This is the proven approach:

### Ask for clarification first (before writing any code)

Use `AskUserQuestion` to confirm:
1. Which courses to build (offer a recommended list)
2. Any special features needed
3. Whether to accept partial output if budget limit is hit

### Agent model

Always use `model: "sonnet"` in Agent tool calls. The SAP Hyperspace proxy rejects `claude-sonnet-4-5-thinking` and similar variants.

### Batching

- **Content agents**: 1–2 courses per agent (each course is ~8 modules × content = large)
- Each agent prompt must be fully self-contained (agents start with zero context)
- Include: kube-dojo root path, exact directory names, format rules, flag generation commands

### Example agent prompt structure

```
You are working on the kube-dojo project at `/path/to/kube-dojo`.

Build course-NN-slug with these specs:
- Modules: [list with brief description of each]
- Challenges: [list with flagType, difficulty, theme]

Content rules:
1. course.json: id = "course-NN-slug", order = NN, status = "available"
2. Each module: ## Debugging (5–8 row table) + ## Checkpoint (7–9 questions) at end
3. Flags: printf '%s' 'KUBE{token}' | shasum -a 256 | awk '{print $1}' > flag.sha256
4. setup.sh: set -euo pipefail, dojo-* namespace, idempotent, pin image tags
5. verify.sh (verifier only): set -uo pipefail, fail() helper, no jq
6. After all files: run bash -n on every .sh file and report any errors

[Full spec details...]
```

### Post-agent integrity sweep

After all agents complete, run the sweep above. Fix any issues before committing.

**Common agent mistakes to watch for:**
- Trailing newline in flag.sha256 (most common — check `wc -c`)
- Using `:latest` image tags
- Using `jq` in verify.sh
- Missing `## Checkpoint` or `## Debugging` in modules
- `bash -n` failing due to C code embedded in heredoc-in-string pattern (use mktemp + docker cp)

---

## zsh vs bash — Critical Pitfall

If you're running the integrity sweep or any multi-word variable expansion in a **zsh** shell:

```bash
# WRONG in zsh — entire string is one token, not word-split
for c in $MY_COURSES; do ...

# CORRECT — use bash arrays
MY_COURSES=(course-51-kafka course-52-otel course-53-argocd)
for c in "${MY_COURSES[@]}"; do ...
```

Or run explicitly in bash: `bash -c 'for c in ...'`

---

## After Adding Courses

### Regenerate overview.md files

```bash
node scripts/gen-overview.mjs
```

This reads each course's modules and challenges and generates a syllabus index at `courses/course-NN-slug/overview.md`. The platform renders it as "Syllabus & Learning Path" on the course page. Re-run any time modules or challenges change.

### Update ROADMAP.md

Add rows to the status table. Update the status snapshot line at the top:
```
**59 courses live · 434 modules · 461 challenges**
```

Get current counts:
```bash
find courses -maxdepth 1 -name "course-*" -type d | wc -l   # courses
find courses -name "*.md" -path "*/modules/*" | wc -l         # modules
find courses -name "challenge.json" | wc -l                    # challenges
```

### Commit message convention

```
feat: add N deep courses (NN-MM) + [optional feature name]

- course-NN: Title (X mod / Y ch)
- course-MM: Title (X mod / Y ch)

Integrity: 0 missing required files, 0 bad flag hashes, 0 script syntax errors.
```

---

## Platform Overview (for context)

The platform (`platform/`) is a Next.js App Router app. It reads content from `../courses/` at request time — no build step needed to add content.

Key files:
- `platform/lib/content.ts` — course/module/challenge loader
- `platform/app/courses/[course]/page.tsx` — course overview (shows overview.md)
- `platform/app/courses/[course]/modules/[module]/page.tsx` — module reader (shows "Module X of Y")
- `platform/app/courses/[course]/challenges/[challenge]/page.tsx` — challenge page (LabTerminal embedded)
- `platform/components/LabTerminal.tsx` — browser lab terminal (Docker + ttyd)
- `platform/app/api/labs/` — lab container lifecycle API

**Never break the platform type check:**
```bash
cd platform && npx tsc --noEmit
```

---

## Lab Terminal Feature

The browser-based lab terminal runs a Docker container with:
- Ubuntu 22.04 + ttyd (web terminal) on port 7681
- `kind` (Kubernetes in Docker)
- `kubectl`, `helm`, `docker` CLI

```
POST /api/labs           → start container, returns { id, port }
GET  /api/labs           → list running lab containers
GET  /api/labs/[id]      → container status + port
DELETE /api/labs/[id]    → stop container
```

The LabTerminal component embeds `http://localhost:{port}` in an iframe on each challenge page. Users need Docker Desktop running locally — there's an amber warning banner if the lab won't start.

---

## Common Mistakes Reference

| Mistake | Symptom | Fix |
|---------|---------|-----|
| `echo` to generate flag hash | Hash is 65 chars (extra newline byte) | Use `printf '%s'` |
| `bash -n` on script with C heredoc in string | `syntax error near unexpected token '('` | Use `mktemp` + `docker cp` pattern |
| `:latest` image tags | Flaky setups when upstream image changes | Pin: `nginx:1.27-alpine` |
| `jq` in verify.sh | Fails on systems without jq | Use `-o jsonpath` or `-o yaml \| grep` |
| `set -e` in verify.sh instead of `set -uo pipefail` + `fail()` | Unhelpful exit on first failure | Use the `fail()` pattern |
| Duplicate `order` values in course.json | Two courses fighting for same position | Check `find courses -name "course.json" \| xargs grep '"order"'` |
| Missing `## Checkpoint`/`## Debugging` in modules | Content spec violation | Append sections per format above |
| zsh word-splitting in integrity scripts | Entire course list treated as one token | Use bash arrays `("${arr[@]}")` |
