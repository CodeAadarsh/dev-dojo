# Backstage Developer Portal — Learning Path & Syllabus

> **Difficulty:** Advanced  
> **Topics:** backstage, developer-portal, platform-engineering, idp, techdocs

---

## About This Course

Build and operate a production-grade internal developer portal using Backstage. Covers the full architecture — React frontend plugin system, Express backend plugin system, software catalog ingestion and entity model, TechDocs with MkDocs, scaffolder templates for golden paths, custom plugin development, the RBAC and permission framework, and GitHub/OIDC authentication. Ends with a blueprint for measuring IDP adoption and driving platform-engineering maturity across the organisation.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Backstage Architecture — Frontend, Backend, Catalog, and the Entity Model

> **Module 01 · Course 62** — Backstage is not a "portal" in the traditional sense — it is a framework for building a developer portal. Understanding its architecture is prerequisite to everything else: how the React plugin system composes a UI, how the Express backend plugin system extends the API, how the catalog ingests entities from arbitrary sources, and what those entities represent.

### Module 02: Software Catalog Setup — catalog-info.yaml, Processors, Discovery

> **Module 02 · Course 62** — The catalog is only as good as the entities inside it. This module covers everything that feeds entities into the catalog: the `catalog-info.yaml` schema, entity processors that enrich and validate, location entities that act as pointers, the GitHub discovery provider that auto-registers repos at scale, and the ownership model that connects components to teams.

### Module 03: TechDocs & MkDocs — Documentation as Code in Backstage

> **Module 03 · Course 62** — TechDocs makes documentation a first-class citizen of your software catalog. Instead of a separate wiki that drifts out of sync with the code, docs live in the same repo as the service, are written in Markdown, versioned with Git, and rendered inside Backstage alongside the catalog entity. This module covers the full TechDocs stack: MkDocs configuration, the docs-as-code convention, the TechDocs builder, publishing to external storage, and the techdocs-core plugin.

### Module 04: Scaffolder Templates — Golden Paths with the Software Scaffolder

> **Module 04 · Course 62** — The Scaffolder is Backstage's service creator. A `Template` entity defines a parameterised workflow: collect input from the developer (via a form), run a sequence of actions (create files from templates, push to GitHub, register the entity in the catalog), and deliver a new repo that follows your golden path standards. This module covers the Template entity schema, the `${{ parameters }}` syntax, the built-in actions, and how to write custom actions.

### Module 05: Plugin Development — Frontend React Plugins and Backend Express Plugins

> **Module 05 · Course 62** — Backstage's real power is extensibility: every catalog page tab, every sidebar link, every backend endpoint is a plugin. This module walks through building a complete plugin from scratch — frontend React component with routing and API calls, backend Express router with database access, the API extension points that connect them, and the proxy plugin for forwarding requests to external services.

### Module 06: RBAC & Authentication — Sign-In, Permissions, and Identity

> **Module 06 · Course 62** — Out of the box, Backstage is unauthenticated. Any engineer can read, edit, and delete any entity. This module covers the full auth and permissions stack: wiring GitHub or OIDC as a sign-in provider, understanding the Backstage identity model, using the permission framework to restrict what authenticated users can do, and writing a custom `PermissionPolicy` that enforces ownership-based access control.

### Module 07: Golden Paths & IDP — Templates, Maturity, and Measuring Adoption

> **Module 07 · Course 62** — An Internal Developer Platform is not a tool you deploy once and declare victory. It is a product: it has users, features, adoption metrics, and a roadmap. This module covers the golden path philosophy and how Backstage implements it via Software Templates, the IDP maturity model from CNCF's Platform Engineering Working Group, and practical approaches to measuring whether your portal is actually improving developer velocity.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Catalog Entity Registration | Medium | verifier | 25 min | 50 pts |
| 2 | TechDocs MkDocs Structure | Medium | verifier | 30 min | 50 pts |
| 3 | Scaffolder Template Parameters | Hard | verifier | 40 min | 100 pts |
| 4 | Custom Scaffolder Action | Insane | verifier | 60 min | 200 pts |
| 5 | API Entity with OpenAPI Spec | Hard | verifier | 40 min | 100 pts |
| 6 | GitHub Discovery Provider Config | Hard | verifier | 35 min | 100 pts |
| 7 | Permission Policy — Restrict Catalog Delete | Insane | verifier | 75 min | 200 pts |
| 8 | System Entity and Service Dependencies | Hard | verifier | 45 min | 100 pts |

### Challenge Objectives

**1. Catalog Entity Registration:** Fix a broken catalog-info.yaml: wrong apiVersion, missing required spec fields, and an invalid owner reference. Make the entity structurally valid so the verifier accepts it.
**2. TechDocs MkDocs Structure:** Create a valid mkdocs.yml and docs/index.md for a service's TechDocs setup. The verifier checks file structure, required nav entries, and the presence of the techdocs-core plugin.
**3. Scaffolder Template Parameters:** Fix a broken Scaffolder Template entity: parameters with invalid JSON Schema types, missing required fields, and broken ui:widget annotations. The template must pass structural validation.
**4. Custom Scaffolder Action:** Implement a custom Backstage scaffolder action called 'acme:write-config' that writes a JSON config file to the scaffolder workspace. The action must pass a provided test harness.
**5. API Entity with OpenAPI Spec:** Create an API entity with type openapi, then update the existing Component entity to link to it via spec.providesApis. The verifier checks both entities and the cross-reference.
**6. GitHub Discovery Provider Config:** Configure the GitHub discovery provider in app-config.yaml to scan a GitHub org for catalog-info.yaml files. The verifier checks the config structure and required fields.
**7. Permission Policy — Restrict Catalog Delete:** Deploy Backstage in kind, then create and register a custom permission policy ConfigMap that restricts catalog entity deletion to entity owners only. The verifier checks the policy plugin is wired into the backend config.
**8. System Entity and Service Dependencies:** Create a System entity, then update three existing service Component entities to reference it via spec.system. The verifier checks all four YAML files for correct cross-references.

---

## Suggested Learning Order

```
Module 1: Backstage Architecture — Frontend, Backend, Catalog, and the Entity Model
  ↓
Module 2: Software Catalog Setup — catalog-info.yaml, Processors, Discovery
  ↓
Module 3: TechDocs & MkDocs — Documentation as Code in Backstage
  ↓
Module 4: Scaffolder Templates — Golden Paths with the Software Scaffolder
  ↓
Module 5: Plugin Development — Frontend React Plugins and Backend Express Plugins
  ↓
Module 6: RBAC & Authentication — Sign-In, Permissions, and Identity
  ↓
Module 7: Golden Paths & IDP — Templates, Maturity, and Measuring Adoption
  ↓
Challenge 1: Catalog Entity Registration
  ↓
Challenge 2: TechDocs MkDocs Structure
  ↓
Challenge 3: Scaffolder Template Parameters
  ↓
Challenge 4: Custom Scaffolder Action
  ↓
Challenge 5: API Entity with OpenAPI Spec
  ↓
Challenge 6: GitHub Discovery Provider Config
  ↓
Challenge 7: Permission Policy — Restrict Catalog Delete
  ↓
Challenge 8: System Entity and Service Dependencies
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
