# MLOps — Learning Path & Syllabus

> **Difficulty:** Advanced → Insane  
> **Estimated time:** 20–28 h  
> **Prerequisites:** Python + ML basics (Course 21 helps), pip install scikit-learn fastapi httpx pytest, Docker + kind for the serving challenge  
> **Topics:** mlops, ml-serving, pipelines, drift, model-registry, kserve

---

## About This Course

Operationalize machine learning: reproducible training, leakage-free data & feature pipelines & feature stores, experiment tracking & a model registry, model serving (REST/gRPC, batching, KServe/BentoML), CI/CD for ML & retraining, and production monitoring (data/concept drift via PSI/KS, performance decay) — each a runnable, pytest-judged exercise, with a finale that serves a model on Kubernetes.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: The ML Lifecycle & Reproducibility

> **Module 01 · Course 24** — Every ML incident I have seen in production traces back to one of two root causes: the model that went live was not the model you think it was, or the run that produced it cannot be repeated. This module is about eliminating both failure modes before they cost you a weekend.

### Module 02: Data & Feature Pipelines

> **Module 02 · Course 24** — "Our features are ready" is the sentence before the most expensive debugging sessions in ML. A feature that looks right in training silently lies in serving. This module is about building pipelines whose correctness you can assert, not just eyeball.

### Module 03: Experiment Tracking & the Model Registry

> **Module 03 · Course 24** — If you can't answer "what model is in production right now and what training run produced it", you don't have an ML system — you have a black box that occasionally gets replaced by a slightly different black box. Experiment tracking and a model registry are how you fix that.

### Module 04: Model Serving

> **Module 04 · Course 24** — Training is a solved problem by the time you reach production. Serving is where ML meets distributed systems, and the failure modes are different in kind: cold starts, p99 cliffs, silent version mismatches, OOM from a request size you didn't test. This module is about building serving infrastructure that you can reason about under load.

### Module 05: CI/CD for ML (CT)

> **Module 05 · Course 24** — Software CI/CD is mature: lint, compile, test, ship, done. ML CI/CD has those same steps *plus* a parallel track where the artifact itself (the model) must be evaluated, compared against a champion, and can silently degrade not because the code changed but because the world did. This module covers the machinery that makes that second track reliable.

### Module 06: Monitoring & Drift

> **Module 06 · Course 24** — A model that shipped clean can silently degrade over months as the world diverges from its training distribution. Unlike a service outage — loud, paged, unambiguous — model decay is quiet: predictions still return 200 OK, latencies look fine, and the only signal is a slow erosion of a business metric nobody looks at until a quarterly review. This module is about detecting that erosion before your users do.

### Module 07: Scaling & Cost

> **Module 07 · Course 24** — A model serving 100 RPS on a single pod is a prototype. A model serving 100 RPS at p99 latency under 200 ms across availability zones, with GPU costs that don't exceed 30% of revenue, is a production system. The gap between the two is almost entirely infrastructure decisions. This module covers the ones that move the needle on cost and scale, with the math to back each one.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Reproducible Training | Medium | verifier | 30 min | 20 pts |
| 2 | Leakage-Free Feature Pipeline | Hard | verifier | 40 min | 25 pts |
| 3 | Model Registry | Medium | verifier | 35 min | 20 pts |
| 4 | Serve a Model | Hard | verifier | 45 min | 25 pts |
| 5 | Detect Drift | Hard | verifier | 50 min | 30 pts |
| 6 | Deploy Model to kind | Hard | verifier | 60 min | 30 pts |

### Challenge Objectives

**1. Reproducible Training:** Implement train() to be fully reproducible — identical predictions on every run — while meeting the accuracy threshold and saving a model artifact.
**2. Leakage-Free Feature Pipeline:** Rebuild a leaky feature pipeline so transforms are fit on train data only and no target-derived features reach the model.
**3. Model Registry:** Implement a file-backed model registry with register, list, promote, and load operations so versioned models and production aliases survive process restarts.
**4. Serve a Model:** Implement a /predict endpoint that validates input with Pydantic, loads the model artifact exactly once at startup, and returns the correct predictions on known inputs.
**5. Detect Drift:** Implement a drift detector using Population Stability Index (PSI) or the Kolmogorov-Smirnov statistic that correctly flags distribution shift in production feature data.
**6. Deploy Model to kind:** Build a model-serving container, load it into the dojo cluster, and deploy it as a Kubernetes Deployment + Service in the dojo-mlops namespace with a /healthz readinessProbe.

---

## Suggested Learning Order

```
Module 1: The ML Lifecycle & Reproducibility
  ↓
Module 2: Data & Feature Pipelines
  ↓
Module 3: Experiment Tracking & the Model Registry
  ↓
Module 4: Model Serving
  ↓
Module 5: CI/CD for ML (CT)
  ↓
Module 6: Monitoring & Drift
  ↓
Module 7: Scaling & Cost
  ↓
Challenge 1: Reproducible Training
  ↓
Challenge 2: Leakage-Free Feature Pipeline
  ↓
Challenge 3: Model Registry
  ↓
Challenge 4: Serve a Model
  ↓
Challenge 5: Detect Drift
  ↓
Challenge 6: Deploy Model to kind
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
