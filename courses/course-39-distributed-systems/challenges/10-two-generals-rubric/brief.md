# Challenge 10 — Two Generals: Solvable vs Fundamentally Impossible

The Two Generals Problem is the foundation of distributed systems theory: **you cannot achieve perfect coordination over an unreliable channel**. The last message in any exchange can always be lost, and no amount of ACKs fixes this — you'd need an ACK for the ACK, ad infinitum.

But the problem is widely **misapplied**. Many coordination problems that look like Two Generals are actually solvable with appropriate protocols. The skill is knowing the difference.

## Mission

Work through the rubric in your work directory and classify 5 scenarios. The flag is embedded in the answer key.

```bash
bash courses/course-39-distributed-systems/challenges/10-two-generals-rubric/setup.sh
cat ~/.kube-dojo-work/course-39/10-two-generals-rubric/rubric.md
```

## Extraction Paths

```bash
cat ~/.kube-dojo-work/course-39/10-two-generals-rubric/answers.md
grep KUBE ~/.kube-dojo-work/course-39/10-two-generals-rubric/answers.md
```
