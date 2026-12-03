# Next.js in Production — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 16–22 h  
> **Prerequisites:** TypeScript/React basics, Node 20+ and pnpm/npm, Docker + kind for the deploy challenge  
> **Topics:** nextjs, react, app-router, rsc, server-actions, vercel

---

## About This Course

Ship Next.js like a pro (your primary stack): the App Router & file conventions, Server vs Client Components, data fetching & caching (fetch cache, revalidation, PPR), Server Actions & mutations, route handlers & middleware, streaming & Suspense, auth patterns, performance (bundle, images, fonts), and deploying — each a runnable, test/build-judged exercise.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The App Router

> **Module 01 · Course 32** — The App Router is not a routing library — it's an execution environment with opinions baked into the file system. You've used it if you've scaffolded a Next.js 13+ app, but most teams use only a fraction of what it gives you. This module goes all the way down.

### Module 02: Server vs Client Components

> **Module 02 · Course 32** — "Just add `'use client'`" is the most common performance anti-pattern in Next.js apps. This module draws the RSC boundary precisely — what can and cannot cross it, how to compose across it, and how to audit a bundle for the damage over-clienting does.

### Module 03: Data Fetching & Caching

> **Module 03 · Course 32** — Next.js 15 ships four distinct caching layers that interact in non-obvious ways. Getting caching right is the difference between a sub-50 ms TTFB and a 2-second page load on every request. Getting it wrong means stale data in production that "can't be reproduced locally."

### Module 04: Server Actions & Mutations

> **Module 04 · Course 32** — Server Actions are the first genuinely new primitive the App Router introduced: RPC-like functions that run on the server, callable from forms and Client Components without a hand-rolled API endpoint. They also introduce the only place in React where you mix server and client trust in a single function call, which makes their security model worth understanding deeply.

### Module 05: Streaming, Suspense & Middleware

> **Module 05 · Course 32** — A slow database query on one part of your page shouldn't hold the HTML hostage. Suspense makes the browser start painting before your slowest `await` finishes. Middleware lets you run logic at the CDN edge before a single component renders. Together they're the biggest reason the App Router is a genuine architectural shift, not just a rename.

### Module 06: Auth & Security

> **Module 06 · Course 32** — Shipping an unprotected Server Action is the modern equivalent of leaving a `/admin/deleteAll` route with no auth check. The App Router moves security boundaries: they're no longer just at the network edge, they're inside your component tree and your action definitions. This module is about knowing exactly where those boundaries are, and defending each one.

### Module 07: Performance & Deployment

> **Module 07 · Course 32** — A Next.js app that works is not the same as one that scores 95+ on Core Web Vitals and costs nothing to run. The last 20% of perf work — bundle analysis, font loading, image sizing, caching headers, and a reproducible container build — is where the gap between intermediate and senior shows most clearly.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Route Handler: Typed API Endpoint | Medium | verifier | 30 min | 20 pts |
| 2 | Server Action: Validated Form Submission | Hard | verifier | 35 min | 25 pts |
| 3 | Caching and Tag-Based Revalidation | Medium | verifier | 30 min | 20 pts |
| 4 | Middleware Auth Guard | Hard | verifier | 40 min | 25 pts |
| 5 | Build Integrity | Hard | verifier | 35 min | 25 pts |
| 6 | Dockerize and Deploy | Hard | verifier | 55 min | 30 pts |

### Challenge Objectives

**1. Route Handler: Typed API Endpoint:** Implement a Next.js App Router route handler that validates request bodies and returns correct HTTP status codes, verified by importing the handler directly — no build required.
**2. Server Action: Validated Form Submission:** Implement a Next.js Server Action that validates its input and returns a discriminated-union result type, tested by importing and calling the action directly.
**3. Caching and Tag-Based Revalidation:** Implement a cached data-access layer using unstable_cache with tag-based revalidation, verified by a call-count harness that confirms repeated reads hit the cache and revalidation busts it.
**4. Middleware Auth Guard:** Implement Next.js middleware that redirects unauthenticated requests to /login for protected paths and passes through public paths and static assets.
**5. Build Integrity:** Find and fix the build-breaking mistake in a small Next.js app so that `npx next build` exits 0.
**6. Dockerize and Deploy:** Build a Next.js standalone Docker image, load it into kind, and deploy it to the dojo-nextjs namespace with a readiness probe on /api/health.

---

## Suggested Learning Order

```
Module 1: The App Router
  ↓
Module 2: Server vs Client Components
  ↓
Module 3: Data Fetching & Caching
  ↓
Module 4: Server Actions & Mutations
  ↓
Module 5: Streaming, Suspense & Middleware
  ↓
Module 6: Auth & Security
  ↓
Module 7: Performance & Deployment
  ↓
Challenge 1: Route Handler: Typed API Endpoint
  ↓
Challenge 2: Server Action: Validated Form Submission
  ↓
Challenge 3: Caching and Tag-Based Revalidation
  ↓
Challenge 4: Middleware Auth Guard
  ↓
Challenge 5: Build Integrity
  ↓
Challenge 6: Dockerize and Deploy
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
