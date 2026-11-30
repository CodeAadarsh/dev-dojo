# Challenge 04 — CAP / PACELC: Pick Your Poison

Three senior engineers are debating database choices in a design review. The transcript:

> **Engineer A**: "We need this to be highly available. I want CP."
> **Engineer B**: "Wait — CP means consistent, NOT available. You want AP."
> **Engineer A**: "I know, I know. But we also need it to respond fast in normal operation."
> **Engineer C**: "That's not CAP. That's the ELC half of PACELC. CAP only tells you what happens during a partition."

They're right to be confused — CAP is widely misunderstood, and PACELC fills the gap.

## Mission

Work through `rubric.md` in your work directory. Classify three real system descriptions on the CAP/PACELC grids, then answer five scenario questions. The flag is embedded in the answer key — only read it after completing the analysis.

## Context

```bash
bash courses/course-39-distributed-systems/challenges/04-cap-pick-your-poison/setup.sh
cat ~/.kube-dojo-work/course-39/04-cap-pick-your-poison/rubric.md
```

## The PACELC Grid

```
                    During Partition:    During Normal Op:
                    ─────────────────    ─────────────────
  PA/EL:  Cassandra default, DynamoDB default  → AP + fast (latency wins)
  PA/EC:  (unusual) AP + consistent during normal ops
  PC/EL:  (unusual) CP + fast during normal ops
  PC/EC:  etcd, ZooKeeper, Spanner, MySQL (w=majority) → CP + consistent always
```

## Extraction Paths

The flag lives in `~/.kube-dojo-work/course-39/04-cap-pick-your-poison/answers.md`:

1. `cat ~/.kube-dojo-work/course-39/04-cap-pick-your-poison/answers.md`
2. `grep KUBE ~/.kube-dojo-work/course-39/04-cap-pick-your-poison/answers.md`
3. The flag is at the bottom of the correct analysis — scroll down
