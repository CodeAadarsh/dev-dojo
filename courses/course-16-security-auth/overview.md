# Security & Authentication — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 16–22 h  
> **Prerequisites:** Backend basics (Courses 10/12/15 help), HTTP, cookies & TLS basics, python3 for the hands-on  
> **Topics:** security, authentication, oauth2, jwt, mfa, webauthn, owasp

---

## About This Course

Every way to prove who you are and lock down what you can do: password hashing & sessions, JWT, OAuth2/OIDC (auth-code + PKCE, client-credentials, device), SAML & enterprise SSO, API keys & mTLS, MFA (TOTP) & passwordless (WebAuthn/passkeys), plus authorization (RBAC/ABAC/ReBAC) and the OWASP Top 10 (XSS, SQLi, CSRF, SSRF, IDOR) — built and attacked hands-on, then hardened.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: AuthN vs AuthZ & the Threat Model

> **Module 01 · Course 16** — Before a single line of auth code, you need a precise threat model. Most security incidents aren't clever zero-days; they're the gap between "we check who you are" and "we forgot to check what you're allowed to do." This module fixes that gap in your mental model.

### Module 02: Passwords & Sessions

> **Module 02 · Course 16** — The most common credential-related breach isn't a clever crypto break. It's a leaked database dump where passwords were hashed with MD5 in 2015, and half the list was cracked in eight hours with a GPU. This module builds the stack that makes that outcome impossible.

### Module 03: JWT, OAuth2 & OIDC

> **Module 03 · Course 16** — OAuth2 is not an authentication protocol. OIDC is. JWT is not a protocol at all — it's a container. Understanding which layer each lives at is the difference between building a secure delegated-auth flow and building a confused mess that lets attackers swap tokens between systems.

### Module 04: Federation, SSO & Service-to-Service Auth

> **Module 04 · Course 16** — Single sign-on exists to stop every application from being its own password database. Federation exists to stop every company from being its own IdP. And workload identity exists because service-to-service trust built on shared secrets is the brittle thing you quietly maintain until the day it isn't. This module is about all three layers: how they compose, where they break, and what a secure implementation actually looks like in production.

### Module 05: MFA & Passwordless

> **Module 05 · Course 16** — A password is a single point of compromise. MFA degrades that to a two-point compromise. Passwordless eliminates the password entirely and replaces it with a cryptographic proof that is phishing-resistant by construction. This module covers how all three layers actually work at the protocol level, where each one's defenses end, and what a production hardening decision looks like when you're choosing between them.

### Module 06: Authorization & App Security

> **Module 06 · Course 16** — Authentication proves who you are. Authorization decides what you're allowed to do after that. And application security is everything that goes wrong between the moment a request arrives and the moment a response leaves. This module combines all three: authorization models deep enough to build a Zanzibar-style system, policy engines you'd actually deploy in production, and OWASP's top hitters — not as a checklist, but as exploitable vulnerabilities you build and break in your dojo before hardening them.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Secure Password Auth | Medium | verifier | 30 min | 20 pts |
| 2 | JWT Hardening | Hard | verifier | 35 min | 25 pts |
| 3 | OAuth2 PKCE | Hard | verifier | 35 min | 25 pts |
| 4 | TOTP MFA from Scratch | Medium | verifier | 40 min | 20 pts |
| 5 | RBAC + ABAC Policy Engine | Hard | verifier | 50 min | 25 pts |
| 6 | Break and Fix: IDOR in an Order API | Hard | verifier | 60 min | 30 pts |

### Challenge Objectives

**1. Secure Password Auth:** Implement register/login using argon2id hashing so the hidden pytest suite confirms no plaintext or MD5 storage and correct credential verification.
**2. JWT Hardening:** Implement issue_jwt and verify_jwt that sign HS256, set all required claims, and reject alg:none, wrong signatures, expired tokens, and wrong audiences.
**3. OAuth2 PKCE:** Implement the PKCE S256 code_verifier/code_challenge generation and server-side verification so the harness confirms correct derivation and mismatch rejection.
**4. TOTP MFA from Scratch:** Implement RFC 6238 TOTP — generate a 6-digit code from a secret + timestamp, then verify it with a ±1-step window and replay rejection — using only the Python standard library.
**5. RBAC + ABAC Policy Engine:** Build an authorize(user, action, resource) function that combines role-based access control with an attribute rule that prevents IDOR — users can only edit their own resources.
**6. Break and Fix: IDOR in an Order API:** Diagnose and fix a broken-access-control bug in a pre-built FastAPI app where any authenticated user can read any order — then prove the fix with the verifier.

---

## Suggested Learning Order

```
Module 1: AuthN vs AuthZ & the Threat Model
  ↓
Module 2: Passwords & Sessions
  ↓
Module 3: JWT, OAuth2 & OIDC
  ↓
Module 4: Federation, SSO & Service-to-Service Auth
  ↓
Module 5: MFA & Passwordless
  ↓
Module 6: Authorization & App Security
  ↓
Challenge 1: Secure Password Auth
  ↓
Challenge 2: JWT Hardening
  ↓
Challenge 3: OAuth2 PKCE
  ↓
Challenge 4: TOTP MFA from Scratch
  ↓
Challenge 5: RBAC + ABAC Policy Engine
  ↓
Challenge 6: Break and Fix: IDOR in an Order API
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
