# DSA for Tier-1 Interviews — Learning Path & Syllabus

> **Difficulty:** Intermediate → Advanced  
> **Estimated time:** 25–40 h  
> **Prerequisites:** One language (Python recommended), Big-O basics, python3 + pytest  
> **Topics:** dsa, algorithms, interviews, data-structures, problem-solving

---

## About This Course

The patterns that crack Tier-1 coding rounds: complexity analysis, two-pointers & sliding window, hashing/stacks/heaps, linked lists/trees/tries, graphs (BFS/DFS, topological sort, union-find, Dijkstra), and recursion/backtracking/DP — each a judged, pytest-graded problem you solve under a timer.

---

## Modules

This course has **6 guided reading modules**. Work through them in order — each ends with a Checkpoint section to test your understanding before moving on.

### Module 01: Complexity & the Interview Frame

> **Module 01 · Course 13** — You already know Big-O exists. The gap between a candidate who says "O(n log n)" and one who gets the offer is everything else: *which* O, what it actually costs to ignore space, how amortized analysis works, and — most importantly — the structured monologue that stops an interviewer from writing "silent coder" on your sheet.

### Module 02: Arrays, Two-Pointers & Sliding Window

> **Module 02 · Course 13** — Arrays are the substrate of half the Tier-1 problem set. Two-pointers and sliding window are the two transformations that take brute-force O(n²) or O(n·k) array scans down to O(n). The skill is not knowing the transforms exist — it's deciding *which* variant to use, setting up the invariant precisely, and terminating without an off-by-one.

### Module 03: Hashing, Stacks, Queues & Heaps

> **Module 03 · Course 13** — Hash maps get over-used, monotonic stacks get under-used, and heaps get misused. This module is about knowing which tool resolves which shape of problem, the O(n) vs O(n log n) fork that a heap/sort decision creates, and the two classes of bugs — mutating while iterating and heaping on the wrong key — that kill otherwise-correct solutions.

### Module 04: Linked Lists, Trees & Tries

> **Module 04 · Course 13** — Pointer problems look deceptively simple on paper. The interview room is where you discover your mental model has a subtle off-by-one. This module fixes the model, not the specific question — because Tier-1 interviewers rotate questions constantly but test the same five pointer-manipulation patterns every time.

### Module 05: Graphs

> **Module 05 · Course 13** — Every graph problem at a Tier-1 interview reduces to one of five primitives: reachability (DFS/BFS), ordering (topological sort), connectivity (union-find), shortest path (BFS on unweighted, Dijkstra on weighted), and cycle detection. Master the primitives and the "novel" problems become templates with a new coat of paint.

### Module 06: Recursion, Backtracking & Dynamic Programming

> **Module 06 · Course 13** — DP is the problem type most candidates say they "know" and most candidates fail under time pressure. The failure isn't missing the algorithm — it's not having a repeatable framework for deriving the state space before touching the keyboard. This module gives you that framework.

---

## Challenges

This course has **8 hands-on challenges**. Each challenge plants a scenario in your terminal; you investigate and capture the flag.

| # | Challenge | Difficulty | Type | Est. | Points |
|---|-----------|-----------|------|------|--------|
| 1 | Sliding Window Maximum | Medium | verifier | 30 min | 20 pts |
| 2 | Min Stack | Medium | verifier | 25 min | 20 pts |
| 3 | Top K Frequent Elements | Medium | verifier | 30 min | 20 pts |
| 4 | Detect Cycle in a Linked List | Medium | verifier | 25 min | 20 pts |
| 5 | Course Schedule | Hard | verifier | 35 min | 25 pts |
| 6 | Coin Change | Hard | verifier | 30 min | 25 pts |
| 7 | Find the Cycle Entry | Medium | verifier | 30 min | 25 pts |
| 8 | Word Break | Medium | verifier | 40 min | 30 pts |

### Challenge Objectives

**1. Sliding Window Maximum:** Return the maximum element in each contiguous window of size k as it slides across the array, in O(n) time using a monotonic deque.
**2. Min Stack:** Design a stack that supports push, pop, top, and getMin — all in O(1) time and O(n) space.
**3. Top K Frequent Elements:** Return the k most frequent elements from an array; the solution must run better than O(n log n) — understand and implement both the heap (O(n log k)) and bucket-sort (O(n)) approaches.
**4. Detect Cycle in a Linked List:** Detect whether a singly-linked list contains a cycle using Floyd's tortoise-and-hare algorithm in O(1) space.
**5. Course Schedule:** Given n courses and prerequisite pairs, return a valid completion order using topological sort (Kahn's BFS), or an empty list if a cycle makes it impossible.
**6. Coin Change:** Given coin denominations and a target amount, find the minimum number of coins needed to make exactly that amount, or -1 if it is impossible.
**7. Find the Cycle Entry:** Implement Floyd's cycle detection to detect a cycle and return its entry node — not just a boolean.
**8. Word Break:** Implement word break using both memoization and tabulation, proving you can mechanically translate between the two DP forms.

---

## Suggested Learning Order

```
Module 1: Complexity & the Interview Frame
  ↓
Module 2: Arrays, Two-Pointers & Sliding Window
  ↓
Module 3: Hashing, Stacks, Queues & Heaps
  ↓
Module 4: Linked Lists, Trees & Tries
  ↓
Module 5: Graphs
  ↓
Module 6: Recursion, Backtracking & Dynamic Programming
  ↓
Challenge 1: Sliding Window Maximum
  ↓
Challenge 2: Min Stack
  ↓
Challenge 3: Top K Frequent Elements
  ↓
Challenge 4: Detect Cycle in a Linked List
  ↓
Challenge 5: Course Schedule
  ↓
Challenge 6: Coin Change
  ↓
Challenge 7: Find the Cycle Entry
  ↓
Challenge 8: Word Break
```

> **Track your progress** using the platform — solved challenges show a checkmark on the course page, and each module page shows "Module X of Y" so you always know where you are.
