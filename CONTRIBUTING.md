# Contributing to DevDojo

## Pull request guide

1. **Branch** from `main`: `feat/course-NN-slug`, `fix/<topic>`, `docs/<topic>`.
2. **Make the change.** For content, follow [CONTENT_SPEC.md](./CONTENT_SPEC.md); copy an existing challenge as a starting point.
3. **Check locally**
   ```bash
   bash .github/scripts/validate-content.sh
   cd platform && pnpm install && pnpm typecheck && pnpm build
   ```
4. **Commit** with a conventional prefix: `feat:`, `fix:`, `docs:`, `chore:`, `ci:`.
5. **Open a PR** against `main` and fill in the template. Keep one course (or one concern) per PR.
6. **Wait for the bots**, fix any red checks, then request review. Squash-merge; the PR number is appended to the commit title.

Adding a course also means updating the counts and table in `ROADMAP.md` and `README.md`.

## What the bots do

| Bot | Trigger | Result |
|-----|---------|--------|
| **CI** (`ci.yml`) | every PR / push to `main` | platform typecheck + build, and content validation (required files, valid JSON, sha256 flags) |
| **PR Preview** (`pr-preview.yml`) | PR opened / updated | sticky comment listing changed courses with rendered links to each changed `.md` on the PR branch |
| **Vercel preview** (same workflow) | same-repo PRs, only if secrets are set | comment with a live deployment URL |
| **Labeler** (`labeler.yml`) | PR opened / updated | adds `content`, `platform`, `labs`, `docs`, `ci` labels from changed paths |
| **Dependabot** | weekly | PRs for `platform/` npm deps and GitHub Actions versions |

### Enabling the live Vercel preview

Add repository secrets `VERCEL_TOKEN`, `VERCEL_ORG_ID`, `VERCEL_PROJECT_ID` (create the project with root directory `platform`). Without them the job is skipped. Note the platform stores progress in local SQLite, so a hosted preview is read-only for browsing content; use the local command below to try challenges.

### Previewing a PR locally

```bash
gh pr checkout <number>
cd platform && pnpm install && pnpm dev   # http://localhost:4477
```

Fork PRs get the CI and preview comment on a best-effort basis (GitHub gives fork workflows a read-only token), and never receive the Vercel secrets.
