# Testing in Python — From Zero to Confident — Learning Path & Syllabus

> **Difficulty:** Beginner → Advanced  
> **Estimated time:** 18–26 h  
> **Prerequisites:** Comfortable reading & writing basic Python (functions, classes, imports), python3.10+ with pip, pip install pytest pytest-cov hypothesis pytest-asyncio httpx fastapi  
> **Topics:** python, testing, pytest, tdd, mocking, fixtures, hypothesis, coverage, ci

---

## About This Course

Learn to test Python code from absolute zero — what a test even is — and ramp to the depth a senior engineer is expected to have. Covers the pytest model end to end: assertions, fixtures and dependency injection, parametrization and markers, mocking and test doubles (and when NOT to mock), test-driven development, coverage as a tool (not a goal), property-based testing with Hypothesis, async tests, and testing real systems — APIs, databases, and pytest in CI. Every challenge grades the one thing that matters: can your tests pass on correct code AND catch the bugs? Verifiers mutate the code behind your back and your suite has to notice.

---

## Modules

This course has **8 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Why We Test & Your First Test

> **Module 01 · Course 36** — Before any framework, before pytest, before fixtures and mocks, you need one idea in your bones: **a test is just code that checks other code did what you claimed.** That's it. If you can write an `if` statement, you can write a test. This module takes you from "I've never written a test" to a green test suite you ran yourself — slowly, in plain language. Everything after this builds on it.

### Module 02: pytest Fundamentals — Assertions, Structure & Selection

> **Module 02 · Course 36** — You can write a passing test now. This module makes you *fluent*: how pytest's plain-`assert` magic actually works, how to assert on every kind of value (not just `==`), how to compare floats without getting burned, how to organize tests as a suite grows, and how to run exactly the subset you care about. These are the controls you'll touch every single day.

### Module 03: Fixtures — Setup, Teardown & Dependency Injection

> **Module 03 · Course 36** — Tests need a world to run in: a database connection, a temp file, a configured object, a logged-in client. Building that world inline, in every test, is how suites rot — the same ten setup lines copy-pasted into forty tests, each slightly drifted. Fixtures are pytest's answer: write the setup once, *declare* what each test needs, and pytest injects it. This is the single most important pytest feature. Get it right and your tests stay small, readable, and fast.

### Module 04: Parametrization & Markers

> **Module 04 · Course 36** — You just wrote a test for one input. But real correctness lives at the *edges*: zero, empty, negative, the boundary, the Unicode name, the leap day. Copy-pasting a test seven times with different numbers is how you end up with seven tests that drifted apart. Parametrization runs **one** test body against a **table** of inputs — concise, exhaustive, and each case reported separately. Then markers let you label, skip, and conditionally expect-fail tests. Together they turn a handful of tests into thorough coverage.

### Module 05: Mocking & Test Doubles

> **Module 05 · Course 36** — Real code talks to things you can't or shouldn't touch in a test: a payment API, the system clock, a database, the filesystem, `random`. A test that hits a live API is slow, flaky, and might charge a credit card. The answer is a **test double** — a stand-in you control. This module teaches the whole family (stub, mock, fake, spy), Python's `unittest.mock`, the one rule everyone gets wrong (*where* to patch), and — most importantly — **when not to mock at all**, because over-mocking produces tests that pass while the system is broken.

### Module 06: Test-Driven Development & Coverage

> **Module 06 · Course 36** — So far you've written tests *after* the code. TDD flips the order: write a failing test first, make it pass, clean up — repeat. It sounds backwards and feels slow for about a day, then it changes how you design code. This module teaches the red-green-refactor loop as a practical discipline (not a religion), then covers **coverage**: how to measure which lines your tests exercise, why branch coverage matters more than line coverage, and the crucial lesson that *100% coverage does not mean correct*.

### Module 07: Property-Based Testing & Async Tests

> **Module 07 · Course 36** — Example-based tests check the inputs *you thought of*. But bugs hide in the inputs you didn't: the empty string, the emoji, the integer one past the boundary, the list that's already sorted. **Property-based testing** flips the burden — you state a *property* that must hold for *all* inputs, and the library (Hypothesis) generates hundreds of cases trying to break it, then shrinks any failure to the smallest example. The second half of this module covers testing **async** code, since so much modern Python (FastAPI, aiohttp, asyncio services) is `async def`.

### Module 08: Testing Real Systems — APIs, Databases & CI

> **Module 08 · Course 36** — Unit tests on pure functions are the easy part. Real applications have an HTTP layer, a database, external services, and a CI pipeline that must run all of it on every push. This capstone module shows how to test a web API with a test client (no running server), how to give each database test a clean, isolated world via transaction rollback, how to keep a suite fast and non-flaky at scale, and how to wire pytest into GitHub Actions. It ties together everything: fixtures, mocking, parametrization, coverage, and the test pyramid that tells you how much of each to write.

---

## Challenges

This course has **7 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | First Assertions | Easy | verifier | 35 min | 20 pts |
| 2 | Fixtures & Teardown | Medium | verifier | 45 min | 30 pts |
| 3 | Parametrize the Edges | Medium | verifier | 45 min | 30 pts |
| 4 | Mock the Boundary | Hard | verifier | 55 min | 40 pts |
| 5 | TDD a Feature | Hard | verifier | 60 min | 40 pts |
| 6 | Properties Outlast Examples | Hard | verifier | 55 min | 40 pts |
| 7 | Test a Real API End-to-End | Insane | verifier | 90 min | 60 pts |

### Challenge Objectives

**1. First Assertions:** Write a pytest suite for a small Account class that passes on the correct code AND fails on every planted bug — proving your assertions actually pin the behavior.
**2. Fixtures & Teardown:** Test a file-backed key-value store using a pytest fixture (with tmp_path) that gives each test a fresh, isolated store — and whose assertions catch every planted bug.
**3. Parametrize the Edges:** Use @pytest.mark.parametrize to test an integer-to-Roman-numeral converter across enough edge cases that every planted bug — subtractive notation, both range boundaries, off-by-one — is caught.
**4. Mock the Boundary:** Test a module that calls an external weather API without ever touching the network — the verifier blocks sockets, so you MUST mock the boundary — while your assertions still catch every bug in the parsing and classification logic.
**5. TDD a Feature:** Build a pricing/discount function test-first: implement it to a precise spec, and write your own tests thorough enough to hit a 90% branch-coverage gate while a hidden suite confirms the implementation is correct.
**6. Properties Outlast Examples:** Use Hypothesis to property-test a run-length encode/decode pair so that generated inputs — not hand-picked examples — expose every planted bug via the round-trip and length properties.
**7. Test a Real API End-to-End:** Test a FastAPI notes service with TestClient: CRUD happy paths, status codes, 404/422 error paths, per-test isolation of shared state, and a mocked external enrichment call — catching every planted bug with the network blocked.

---

## Suggested Learning Order

```
Module 1: Why We Test & Your First Test
  ↓
Module 2: pytest Fundamentals — Assertions, Structure & Selection
  ↓
Module 3: Fixtures — Setup, Teardown & Dependency Injection
  ↓
Module 4: Parametrization & Markers
  ↓
Module 5: Mocking & Test Doubles
  ↓
Module 6: Test-Driven Development & Coverage
  ↓
Module 7: Property-Based Testing & Async Tests
  ↓
Module 8: Testing Real Systems — APIs, Databases & CI
  ↓
Challenge 1: First Assertions
  ↓
Challenge 2: Fixtures & Teardown
  ↓
Challenge 3: Parametrize the Edges
  ↓
Challenge 4: Mock the Boundary
  ↓
Challenge 5: TDD a Feature
  ↓
Challenge 6: Properties Outlast Examples
  ↓
Challenge 7: Test a Real API End-to-End
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
