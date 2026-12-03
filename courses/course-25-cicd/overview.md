# CI/CD Pipelines — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Estimated time:** 14–20 h  
> **Prerequisites:** Git + command-line comfort, python3 + pyyaml for the config challenges, Docker + kind for the build/deploy challenges  
> **Topics:** cicd, github-actions, pipelines, progressive-delivery, gitops, supply-chain

---

## About This Course

Build delivery pipelines that are fast, safe and secure: GitHub Actions (workflows, jobs, matrix, caching, secrets, OIDC), build/test/lint gates & coverage, container build + scan (trivy) + sign (cosign/SBOM), deployment strategies (blue-green, canary, progressive), GitOps handoff to Argo CD, and pipeline supply-chain security (pinned actions, least privilege). Challenges author real pipeline config and run real gates.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: CI/CD Principles & the Pipeline

> **Module 01 · Course 25** — Before you wire up a single workflow YAML, you need a precise mental model of *what you're building and why*. Cargo-culting Actions from a blog post gets you green badges; understanding the underlying contracts gets you pipelines that survive 6-month-old codebases, on-call rotations, and a PR from an intern who thinks `git push --force main` is normal.

### Module 02: GitHub Actions, Deeply

> **Module 02 · Course 25** — GitHub Actions is the default CI/CD platform for most teams shipping software in 2025. This module is not a tour of the YAML keys — the docs cover that. This is the mental model: how jobs fan out and fan in, how the security boundary actually works, and how you wire cloud credentials without embedding a secret that will be in a breach report six months from now.

### Module 03: Build & Test Gates

> **Module 03 · Course 25** — "All tests pass" is the weakest possible guarantee a pipeline can offer. A suite where 30% of failures are intermittent, where coverage is gamed by testing getters, and where the e2e suite takes 25 minutes and fails every Tuesday tells you nothing. This module is about building a test layer that means something — and wiring it to branch protection so it actually blocks bad code, not just bad luck.

### Module 04: Containers: Build, Scan & Sign

> **Module 04 · Course 25** — Shipping a Docker image is easy. Shipping a Docker image you can trust — that is reproducible, scanned for known vulnerabilities, tied to an auditable identity, and verifiable at deploy time — is the gap between a hobbyist pipeline and a production supply chain. This module is about closing that gap. Post-SolarWinds, post-Log4Shell, "we didn't know what was in the image" is not an acceptable answer.

### Module 05: Deployment Strategies

> **Module 05 · Course 25** — Shipping is risk. Every deployment strategy in this module is a different answer to the same question: *how do you move traffic from version N to version N+1 while keeping your error budget intact?*

### Module 06: GitOps & Workflow Engines

> **Module 06 · Course 25** — CI answers "is this code good enough to ship?" CD answers "is it actually running in prod?" Most pipeline problems come from blurring those two questions. This module draws the line clearly, shows how Argo CD picks up where GitHub Actions puts down, and covers when to reach for Argo Workflows or Tekton instead of bolting more YAML onto your GHA pipeline.

### Module 07: Pipeline & Supply-Chain Security

> **Module 07 · Course 25** — Your pipeline has `contents:write`, can push to production, and runs arbitrary code on every pull request. That is not a CI system; it is a privileged server that anyone with a PR can execute commands on. This module is about treating the pipeline as an attack surface from the start, not as an afterthought once an incident teaches you to.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Write a CI Workflow | Medium | verifier | 25 min | 20 pts |
| 2 | Pipeline Gates | Medium | verifier | 30 min | 20 pts |
| 3 | Matrix Builds and Dependency Cache | Medium | verifier | 25 min | 20 pts |
| 4 | Dockerize Multi-Stage: Build Slim, Run Non-Root | Medium | verifier | 30 min | 25 pts |
| 5 | Canary Rollout: Traffic Split by Replica Ratio | Hard | verifier | 35 min | 30 pts |
| 6 | GitOps Handoff: CI Builds, CD Syncs | Hard | verifier | 30 min | 30 pts |

### Challenge Objectives

**1. Write a CI Workflow:** Author a GitHub Actions workflow that triggers on push and pull_request, with a single job containing checkout, setup, lint, and test steps.
**2. Pipeline Gates:** Fix a broken Makefile gate that silently swallows test failures, add a 'ci' target chaining lint->test->build, and fix the underlying bug so make ci exits 0.
**3. Matrix Builds and Dependency Cache:** Author a GitHub Actions workflow with a build matrix covering at least two versions and a dependency cache step, so regressions are caught per-version without paying full install time on every run.
**4. Dockerize Multi-Stage: Build Slim, Run Non-Root:** Write a multi-stage Dockerfile for a Go HTTP server — compile in a full SDK stage, copy only the binary into a minimal Alpine runtime stage, and enforce a non-root user — reducing image size by ~98% and zeroing out SDK-layer CVEs.
**5. Canary Rollout: Traffic Split by Replica Ratio:** Add a canary Deployment for v1.1 alongside the stable v1.0 Deployment already running in dojo-cicd, using a shared Service selector so replica count controls the traffic split — the foundational pattern for progressive delivery without a service mesh.
**6. GitOps Handoff: CI Builds, CD Syncs:** Model the CI/CD boundary: create an ArgoCD Application with automated sync that deploys a Git path to dojo-cicd-gitops, representing the handoff where CI ends (image tagged, manifest updated) and CD takes over (cluster converges to Git).

---

## Suggested Learning Order

```
Module 1: CI/CD Principles & the Pipeline
  ↓
Module 2: GitHub Actions, Deeply
  ↓
Module 3: Build & Test Gates
  ↓
Module 4: Containers: Build, Scan & Sign
  ↓
Module 5: Deployment Strategies
  ↓
Module 6: GitOps & Workflow Engines
  ↓
Module 7: Pipeline & Supply-Chain Security
  ↓
Challenge 1: Write a CI Workflow
  ↓
Challenge 2: Pipeline Gates
  ↓
Challenge 3: Matrix Builds and Dependency Cache
  ↓
Challenge 4: Dockerize Multi-Stage: Build Slim, Run Non-Root
  ↓
Challenge 5: Canary Rollout: Traffic Split by Replica Ratio
  ↓
Challenge 6: GitOps Handoff: CI Builds, CD Syncs
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
