# Data Science with Python — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 24–32 h  
> **Prerequisites:** Python basics, pip install numpy pandas scikit-learn matplotlib, High-school stats helps  
> **Topics:** data-science, python, pandas, numpy, scikit-learn, machine-learning, statistics

---

## About This Course

End-to-end data science in Python: NumPy vectorization, pandas for wrangling & cleaning, exploratory analysis & visualization (matplotlib/seaborn), probability & statistics (distributions, hypothesis testing, confidence intervals), feature engineering, the scikit-learn workflow (regression, classification, clustering), model evaluation & cross-validation, pipelines & data-leakage avoidance, and a capstone — each step a runnable, pytest-checked exercise on real datasets.

---

## Modules

This course has **7 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: NumPy & Vectorization

> **Module 01 · Course 21** — NumPy is not a library you sprinkle on top of Python; it is a different execution model. The gap between a Python loop and a NumPy ufunc is not a constant factor — on production-scale arrays it is 50–200x. This module explains *why*, then gives you the mental model to write vectorized code from scratch instead of just copying patterns you've seen.

### Module 02: pandas: Wrangling & Cleaning

> **Module 02 · Course 21** — pandas is where most real data work happens. Unlike NumPy, the interesting bugs here are not performance bugs — they are correctness bugs that produce the wrong answer silently. `SettingWithCopyWarning`, silent dtype promotion, and merge key explosions are not edge cases; they are the exact traps that cause bad model inputs and wrong dashboards. This module covers the full wrangling toolkit plus the failure modes.

### Module 03: EDA & Visualization

> **Module 03 · Course 21** — Every modeling failure I've seen at SAP had a visible warning in the data that a proper EDA would have caught: a bimodal distribution that looked unimodal at default bin sizes, an outlier customer worth 500x the median that was pulling every regression coefficient, a date column whose distribution showed a sharp cliff the day the logging format changed. Visualization is not decorative — it is the fastest anomaly detector you have.

### Module 04: Statistics & Probability for DS

> **Module 04 · Course 21** — Most "data science" mistakes are not coding bugs — they are statistical errors that produce confident-looking numbers with no valid meaning. A p-value of 0.04 that is the result of testing 30 hypotheses is noise. A confidence interval that assumes normality on a right-skewed revenue metric is wrong. An A/B test stopped the moment the result turns significant is p-hacking. This module gives you the statistical grounding to avoid those mistakes and to spot them in other people's work.

### Module 05: The scikit-learn Workflow

> **Module 05 · Course 21** — scikit-learn ships with one of the most elegant API contracts in open-source Python. Learn it once and every algorithm — from linear regression to gradient-boosted trees — slots in identically. This module covers that contract, the preprocessing toolkit, Pipelines, and the regression/classification algorithms you'll actually use at work.

### Module 06: Model Evaluation & Validation

> **Module 06 · Course 21** — The most dangerous number in machine learning is a training accuracy you don't question. This module is about building the mental model and tooling to know whether your model actually works — and knowing the three or four ways it can lie to you while appearing to work.

### Module 07: Unsupervised Learning & a Capstone

> **Module 07 · Course 21** — Unsupervised learning is what you reach for when there are no labels — or when you want to understand the structure of your data before modeling it. This module covers clustering, dimensionality reduction, and feature engineering, then ties the entire course together in a worked capstone you can run end-to-end.

---

## Challenges

This course has **6 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Vectorize It | Medium | verifier | 30 min | 20 pts |
| 2 | Pandas GroupBy — Clean and Aggregate | Medium | verifier | 35 min | 20 pts |
| 3 | Hypothesis Test — Two-Sample t-Test | Hard | verifier | 40 min | 25 pts |
| 4 | Train a Regressor | Hard | verifier | 40 min | 25 pts |
| 5 | Classify without Leakage | Hard | verifier | 50 min | 30 pts |
| 6 | Cluster and Reduce | Hard | verifier | 45 min | 25 pts |

### Challenge Objectives

**1. Vectorize It:** Replace a slow Python-loop computation with a NumPy vectorized equivalent that produces identical results and runs within a tight time budget on a large array.
**2. Pandas GroupBy — Clean and Aggregate:** Clean a messy CSV (wrong dtypes, missing values) and produce the exact groupby aggregation the hidden pytest harness asserts.
**3. Hypothesis Test — Two-Sample t-Test:** Run a two-sample t-test on seeded samples, compute the p-value, and return the correct reject/fail-to-reject decision at alpha=0.05.
**4. Train a Regressor:** Build a scikit-learn Pipeline that scales features and trains a regression model reaching R² ≥ 0.80 on a held-out test set generated with a fixed random seed.
**5. Classify without Leakage:** Identify and eliminate two forms of data leakage from a starter classifier (a leaky feature and preprocessing-before-split), then build a leak-free Pipeline achieving weighted F1 ≥ 0.80 on the held-out test set.
**6. Cluster and Reduce:** Scale a high-dimensional dataset, optionally reduce with PCA, and apply k-means so that recovered cluster labels achieve adjusted Rand index ≥ 0.85 against the known ground-truth structure.

---

## Suggested Learning Order

```
Module 1: NumPy & Vectorization
  ↓
Module 2: pandas: Wrangling & Cleaning
  ↓
Module 3: EDA & Visualization
  ↓
Module 4: Statistics & Probability for DS
  ↓
Module 5: The scikit-learn Workflow
  ↓
Module 6: Model Evaluation & Validation
  ↓
Module 7: Unsupervised Learning & a Capstone
  ↓
Challenge 1: Vectorize It
  ↓
Challenge 2: Pandas GroupBy — Clean and Aggregate
  ↓
Challenge 3: Hypothesis Test — Two-Sample t-Test
  ↓
Challenge 4: Train a Regressor
  ↓
Challenge 5: Classify without Leakage
  ↓
Challenge 6: Cluster and Reduce
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
