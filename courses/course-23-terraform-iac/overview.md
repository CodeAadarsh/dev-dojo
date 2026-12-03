# Terraform & Infrastructure as Code — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 14–20 h  
> **Prerequisites:** Terraform CLI (1.5+), Basic command-line comfort, Internet once (to download providers)  
> **Topics:** terraform, iac, hcl, state, modules, devops

---

## About This Course

Infrastructure as Code with Terraform, hands-on and cloud-free: HCL syntax, providers & resources, variables/outputs/locals, the state file (drift, locking, remote state), modules & composition, count/for_each, and the plan → apply → destroy workflow with CI. Every challenge runs real `terraform` against local-only providers (local/random/null) — no cloud account or credentials required.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: HCL & Providers

> **Module 01 · Course 23** — Infrastructure-as-Code starts with a mindset shift, not a CLI command. Before you can write a single resource block you need to internalize what "declarative" means at the engine level, how HCL maps to that engine, and why providers are not just plugins but the entire surface area of what Terraform can touch.

### Module 02: Resources, Variables, Outputs & Locals

> **Module 02 · Course 23** — Everything you provision lives in a `resource` block. Everything you parameterize lives in a `variable`. Everything you export lives in an `output`. Between them sits `locals` — the computed intermediary that keeps your configs DRY without the footguns of mutable state. This module covers all four, plus the dependency graph that connects them, because understanding the graph is what separates engineers who fight Terraform from engineers who reason with it.

### Module 03: State: The Heart of Terraform

> **Module 03 · Course 23** — Remove the state file and Terraform becomes a script that creates duplicate resources on every run. State is the mechanism that makes the declarative model work: it records what Terraform created so the engine can diff desired vs actual. This module covers what state is, why it behaves the way it does, and how to handle the four ways it can go wrong: drift, stuck locks, lost state, and secrets baked in.

### Module 04: Modules & Composition

> **Module 04 · Course 23** — A Terraform module is just a directory with `.tf` files. That simplicity is the point: the composition model is the same at every level. The module you call from `main.tf` and the root module running `plan` are the same construct. What changes is the surface area: modules expose a typed input/output interface that callers can rely on across environments and teams. This module covers authoring that interface, the sourcing model, composition patterns, and the traps that catch engineers who modularize too early or too abstractly.

### Module 05: Iteration: count, for_each & dynamic

> **Module 05 · Course 23** — The moment your infra grows past "one of everything," you hit the repetition problem: do you copy-paste five nearly-identical `resource` blocks, or do you make Terraform do the loop? This module covers every looping primitive Terraform gives you, why `for_each` beats `count` in most real situations, and the one footgun that has caused more unplanned destroys than any other single Terraform mistake.

### Module 06: Workflow & Environments

> **Module 06 · Course 23** — Writing HCL is the easy part. Operating Terraform across environments — staging, prod, hotfixes, and CI — is where most teams accumulate subtle, expensive mistakes. This module covers the full lifecycle, how to split environments without duplicating everything, and what "Terraform in CI" actually looks like when it's done right.

### Module 07: Provisioners, Secrets & Good Practice

> **Module 07 · Course 23** — This module covers the sharp edges: provisioners (why they exist and why you almost always want something else), the secret-in-state problem (it's worse than you think), testing Terraform code, and the practices checklist that separates a codebase you can trust from one you inherited and fear.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Your First Resource | Easy | verifier | 20 min | 15 pts |
| 2 | Variables and Outputs | Medium | verifier | 30 min | 20 pts |
| 3 | Write a Reusable Module | Hard | verifier | 40 min | 25 pts |
| 4 | Iterate With for_each | Medium | verifier | 30 min | 20 pts |
| 5 | Detect and Fix Configuration Drift | Hard | verifier | 40 min | 30 pts |
| 6 | Random Values and Explicit Dependencies | Hard | verifier | 45 min | 25 pts |

### Challenge Objectives

**1. Your First Resource:** Write your first Terraform configuration: declare a local_file resource, run apply, and watch the file appear on disk.
**2. Variables and Outputs:** Parameterize a local_file resource with typed input variables (including a validation rule) and expose the resulting file path as a Terraform output.
**3. Write a Reusable Module:** Refactor a local_file configuration into a reusable child module, call it from the root with explicit inputs, and wire the module's output back to a root output.
**4. Iterate With for_each:** Use for_each over a map to create one local_file per key, with per-key templated content — all three service manifests must appear with the correct body.
**5. Detect and Fix Configuration Drift:** Understand configuration drift: apply a managed file, mutate it out-of-band, observe terraform plan's exit code 2, then restore the managed content with a follow-up apply.
**6. Random Values and Explicit Dependencies:** Use random_pet and random_id to generate stable values, write them into a local_file, and wire a null_resource trigger + depends_on to enforce correct apply ordering.

---

## Suggested Learning Order

```
Module 1: HCL & Providers
  ↓
Module 2: Resources, Variables, Outputs & Locals
  ↓
Module 3: State: The Heart of Terraform
  ↓
Module 4: Modules & Composition
  ↓
Module 5: Iteration: count, for_each & dynamic
  ↓
Module 6: Workflow & Environments
  ↓
Module 7: Provisioners, Secrets & Good Practice
  ↓
Challenge 1: Your First Resource
  ↓
Challenge 2: Variables and Outputs
  ↓
Challenge 3: Write a Reusable Module
  ↓
Challenge 4: Iterate With for_each
  ↓
Challenge 5: Detect and Fix Configuration Drift
  ↓
Challenge 6: Random Values and Explicit Dependencies
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
