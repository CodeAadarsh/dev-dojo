# FastAPI in Production — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 12–16 h  
> **Prerequisites:** Python basics (async helps), HTTP fundamentals, A running kind cluster for the deploy challenge  
> **Topics:** python, fastapi, async, pydantic, jwt, docker

---

## About This Course

Ship FastAPI like a senior: async & ASGI, Pydantic v2 models & validation, dependency injection, async SQLAlchemy, OAuth2 + JWT auth, background tasks, testing with httpx/pytest-asyncio, auto OpenAPI docs, uvicorn/gunicorn tuning, and Dockerizing + deploying to a kind cluster.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: FastAPI & ASGI Fundamentals

> **Module 01 · Course 15** — FastAPI is not magic. It is a thin layer over Starlette's ASGI implementation and Pydantic's type system. Once you understand what each layer actually does, you stop fighting the framework and start using it as leverage. This module builds that mental model from the protocol up.

### Module 02: Validation & Serialization with Pydantic v2

> **Module 02 · Course 15** — Pydantic v2 is a complete rewrite. The public API looks familiar but the semantics are stricter and several v1 patterns silently break or silently do the wrong thing. This module is the field guide to what changed and how to use it right the first time.

### Module 03: Dependency Injection & App Structure

> **Module 03 · Course 15** — Dependency injection in FastAPI is not a design pattern you opt into for large projects. It is the mechanism that makes test isolation, configuration management, and per-request resource lifetimes work correctly. Get it wrong and your tests share state, your settings are hardcoded, and your DB connections leak.

### Module 04: Async Data & Auth

> **Module 04 · Course 15** — An endpoint that awaits a database call while your connection pool is exhausted is just a slow 500 waiting to happen. This module wires async SQLAlchemy 2.0 correctly, then layers OAuth2 + JWT on top so you understand both halves of the auth handshake before you copy-paste them from a blog post.

### Module 05: Testing & Background Work

> **Module 05 · Course 15** — Tests that pass locally and fail in CI, background tasks that silently swallow the exception you needed to see, and async test suites that explode with "event loop already running" — these are the three failure modes that junior developers accept as mysterious and senior developers eliminate in an afternoon. This module gives you the tools to do the latter.

### Module 06: FastAPI in Production

> **Module 06 · Course 15** — A FastAPI app that works on your laptop is not a production service. This module covers the gap: how many workers to run and why, how to build a container that can't write to its own filesystem by design, what health endpoints Kubernetes actually calls and in what order, and how to get a trace ID into every log line without rewriting your entire app.

---

## Challenges

This course has **11 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | CRUD API with Status Codes | Medium | verifier | 30 min | 20 pts |
| 2 | FastAPI First Principles | Medium | verifier | 35 min | 25 pts |
| 3 | Pydantic v2 Validator | Medium | verifier | 40 min | 30 pts |
| 4 | Validation and Error Envelopes | Medium | verifier | 35 min | 20 pts |
| 5 | Dependency Injection | Hard | verifier | 50 min | 35 pts |
| 6 | Async Auth Endpoints | Medium | verifier | 45 min | 40 pts |
| 7 | JWT OAuth2 — Bearer or 401 | Hard | verifier | 45 min | 25 pts |
| 8 | Async & Background Tasks — Side Effects You Can Observe | Hard | verifier | 40 min | 25 pts |
| 9 | Test Doubles with dependency_overrides | Medium | verifier | 40 min | 35 pts |
| 10 | Deploy to kind | Hard | verifier | 60 min | 50 pts |
| 11 | Dockerize & Deploy — FastAPI to kind | Hard | verifier | 60 min | 30 pts |

### Challenge Objectives

**1. CRUD API with Status Codes:** Implement a complete CRUD API for an 'items' resource with Pydantic v2 request/response models and exact HTTP status codes (POST→201, DELETE→204, missing→404), passing a hidden pytest harness.
**2. FastAPI First Principles:** Repair a broken product catalog: add Pydantic v2 models, fix status codes, properly handle 404, and fix the query param type so all eight harness tests pass.
**3. Pydantic v2 Validator:** Add cross-field validators, enable ORM mode on the response model, and register a custom RequestValidationError handler that returns a consistent error envelope.
**4. Validation and Error Envelopes:** Add Pydantic v2 field constraints to an items API and register custom exception handlers that return a consistent JSON error envelope for 422 and 404 responses.
**5. Dependency Injection:** Refactor a leaky all-in-main.py task API to use a yield dependency, pydantic-settings, and APIRouter so that DI isolation tests pass with app.dependency_overrides.
**6. Async Auth Endpoints:** Implement register, login, and a protected /users/me endpoint using OAuth2PasswordBearer, PyJWT, and passlib; pass a pytest harness that checks every auth scenario including duplicate registration, wrong password, and tampered tokens.
**7. JWT OAuth2 — Bearer or 401:** Wire up FastAPI's OAuth2 password flow: /token issues a signed JWT, protected routes return 401 without a valid Bearer header, and expired or tampered tokens are rejected.
**8. Async & Background Tasks — Side Effects You Can Observe:** Implement an async endpoint that returns immediately and schedules a BackgroundTask with an observable side effect; fix a classic sync-in-async blocking pitfall.
**9. Test Doubles with dependency_overrides:** Make a broken pytest suite pass by implementing dependency_overrides fixtures that swap a live NotificationService for an in-memory recorder, without modifying the app code or the test assertions.
**10. Deploy to kind:** Build a slim multi-stage Docker image with a non-root user, load it into a kind cluster, deploy it with a Deployment and ClusterIP Service, and confirm /health responds 200 — all with readOnlyRootFilesystem: true.
**11. Dockerize & Deploy — FastAPI to kind:** Build a slim FastAPI Docker image with a gunicorn+uvicorn worker, load it into the kind 'dojo' cluster, and deploy a Deployment + Service to namespace dojo-fastapi with a /health readinessProbe.

---

## Suggested Learning Order

```
Module 1: FastAPI & ASGI Fundamentals
  ↓
Module 2: Validation & Serialization with Pydantic v2
  ↓
Module 3: Dependency Injection & App Structure
  ↓
Module 4: Async Data & Auth
  ↓
Module 5: Testing & Background Work
  ↓
Module 6: FastAPI in Production
  ↓
Challenge 1: CRUD API with Status Codes
  ↓
Challenge 2: FastAPI First Principles
  ↓
Challenge 3: Pydantic v2 Validator
  ↓
Challenge 4: Validation and Error Envelopes
  ↓
Challenge 5: Dependency Injection
  ↓
Challenge 6: Async Auth Endpoints
  ↓
Challenge 7: JWT OAuth2 — Bearer or 401
  ↓
Challenge 8: Async & Background Tasks — Side Effects You Can Observe
  ↓
Challenge 9: Test Doubles with dependency_overrides
  ↓
Challenge 10: Deploy to kind
  ↓
Challenge 11: Dockerize & Deploy — FastAPI to kind
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
