# Python Flask in Production — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 12–16 h  
> **Prerequisites:** Python basics, HTTP fundamentals, A running kind cluster for the deploy challenge  
> **Topics:** python, flask, rest, sqlalchemy, gunicorn, testing, docker

---

## About This Course

Take Flask from toy to production: the app factory & blueprints, config & secrets, SQLAlchemy + migrations, auth (sessions & JWT), REST API design, error handling, testing with pytest, gunicorn & WSGI, structured logging, security hardening, Dockerizing, and deploying to a kind cluster.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The App Factory & Blueprints

> **Module 01 · Course 12** — Flask is permissive enough to let you build a service in a single file and it will work. The moment you add a second developer, a background worker, a test suite, or a staging environment, that permissiveness becomes technical debt you pay with every deploy. The app factory pattern removes three structural failure modes at once.

### Module 02: SQLAlchemy & Migrations

> **Module 02 · Course 12** — SQLAlchemy's ORM is powerful enough to be dangerous. The parts most tutorials skip — the identity map, the unit of work, the difference between a detached and a persistent instance — are exactly the parts that produce bugs in production. Know the session lifecycle cold; everything else follows.

### Module 03: Authentication: Sessions & JWT

> **Module 03 · Course 12** — Authentication is the part of the codebase where mistakes cost the most and are discovered the latest. The failure modes are not "wrong output" — they're "silent access to data that should have been off limits." Know what you're choosing when you pick server sessions vs tokens, and know the attacks that target each.

### Module 04: REST APIs, Validation & Error Handling

> **Module 04 · Course 12** — The most common Flask API anti-patterns aren't bad endpoints — they're leaking Python tracebacks to clients, returning `200` with `{"error": "something went wrong"}`, and silently accepting inputs the app was never designed to handle. This module closes those gaps.

### Module 05: Testing & Logging

> **Module 05 · Course 12** — An untested Flask app is a flask of unknown contents. A Flask app without structured logging is dark in production. This module covers both: pytest patterns that don't fight the app factory, and JSON logging that gives you actionable signal when something fails — without drowning you in noise.

### Module 06: Production: Gunicorn, Docker & Kubernetes

> **Module 06 · Course 12** — `flask run` is how you test; it's not how you serve. This module covers the full path from `flask run` to a hardened container running in a kind cluster: gunicorn config, multi-stage Dockerfile, non-root + read-only filesystem, health probes, security headers, and deploying to kind. Each step has a corresponding failure mode you will recognise in production.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | The App Factory | Easy | verifier | 20 min | 15 pts |
| 2 | Notes CRUD with SQLAlchemy | Medium | verifier | 35 min | 20 pts |
| 3 | JWT Login and Protected Routes | Hard | verifier | 40 min | 25 pts |
| 4 | Validate or Regret It | Medium | verifier | 30 min | 20 pts |
| 5 | Test the App You Didn't Write | Medium | verifier | 35 min | 20 pts |
| 6 | Ship It: Gunicorn + Docker + k8s | Hard | verifier | 50 min | 30 pts |

### Challenge Objectives

**1. The App Factory:** Implement create_app() that returns a configured Flask app with /health and /version endpoints registered through a Blueprint.
**2. Notes CRUD with SQLAlchemy:** Define a Note model and wire up five CRUD endpoints backed by SQLite using Flask-SQLAlchemy — all eight harness tests green.
**3. JWT Login and Protected Routes:** Implement /login (issues a signed JWT) and /protected (returns 401 without a valid token, 200 with one) — including rejection of tokens signed with a different key.
**4. Validate or Regret It:** Validate every incoming request body and return a consistent JSON error envelope — 422 for bad input, 404 handlers that never leak HTML.
**5. Test the App You Didn't Write:** Write a complete pytest suite for a given Flask app — all required test functions must exist and pass.
**6. Ship It: Gunicorn + Docker + k8s:** Containerize a Flask app with Gunicorn, load it into the kind cluster, and deploy a Deployment + Service with a /health readinessProbe to namespace dojo-flask.

---

## Suggested Learning Order

```
Module 1: The App Factory & Blueprints
  ↓
Module 2: SQLAlchemy & Migrations
  ↓
Module 3: Authentication: Sessions & JWT
  ↓
Module 4: REST APIs, Validation & Error Handling
  ↓
Module 5: Testing & Logging
  ↓
Module 6: Production: Gunicorn, Docker & Kubernetes
  ↓
Challenge 1: The App Factory
  ↓
Challenge 2: Notes CRUD with SQLAlchemy
  ↓
Challenge 3: JWT Login and Protected Routes
  ↓
Challenge 4: Validate or Regret It
  ↓
Challenge 5: Test the App You Didn't Write
  ↓
Challenge 6: Ship It: Gunicorn + Docker + k8s
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
