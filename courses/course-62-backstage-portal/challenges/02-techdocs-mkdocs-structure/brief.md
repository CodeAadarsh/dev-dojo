# TechDocs MkDocs Structure

TechDocs renders documentation from a `docs/` folder in a Git repository using MkDocs. For this to work, the repository must have a correctly structured `mkdocs.yml` and a `docs/index.md`.

You've been handed the skeleton for a service called `notification-service`. The skeleton has the right directory structure but the `mkdocs.yml` is missing, and the `docs/` folder only has a placeholder README.

## Mission

1. Find the work directory at `~/.kube-dojo-work/backstage-portal/02-techdocs-mkdocs-structure/`
2. Create `mkdocs.yml` in that directory with:
   - `site_name: Notification Service`
   - `docs_dir: docs`
   - `theme.name: material`
   - `plugins` list containing `techdocs-core`
   - A `nav` section with at least these two entries:
     - `Home: index.md`
     - `Architecture: architecture.md`
3. Create `docs/index.md` with at least a top-level heading (`# Notification Service`)
4. Run the verifier: `bash verify.sh`

## File Structure Expected

```
~/.kube-dojo-work/backstage-portal/02-techdocs-mkdocs-structure/
├── mkdocs.yml          ← you create this
├── docs/
│   ├── index.md        ← you create this
│   └── architecture.md ← already exists (do not delete)
```

## Why This Matters

If `mkdocs.yml` is missing or malformed, TechDocs build fails with a cryptic error. If `techdocs-core` is not in the plugins list, the Material theme is not activated and the docs render without the Backstage styling. If `docs/index.md` is missing, MkDocs errors out entirely.
