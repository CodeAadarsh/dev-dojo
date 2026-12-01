# Challenge 01 — B-Tree Page Split

## Background

A B+Tree page holds at most `order - 1` keys before it must split. When a split occurs, the median key is promoted to the parent node as a separator. Understanding exactly when and how splits happen is fundamental to predicting write amplification and planning index design.

## Setup

Run `setup.sh` to create a B-Tree simulator at `~/.kube-dojo-work/database-storage-engines/01-btree-page-split/`.

The simulator creates a B+Tree with **order = 5** (each node holds 2–4 keys, with a maximum of 4 children per internal node).

## Your Task

1. Read the simulator code at `~/.kube-dojo-work/database-storage-engines/01-btree-page-split/btree.py`.
2. The tree starts empty. Insert keys **in ascending order** using the `insert` function.
3. Determine: at which key count does the **first leaf page split** occur?
4. Determine: what is the **split key** (the value that gets promoted to the parent)?
5. Write your answers to `~/.kube-dojo-work/database-storage-engines/01-btree-page-split/answers.txt` in this exact format:

```
split_at_insert=N
split_key=K
```

Where `N` is the number of inserts that triggered the split (1-based: how many keys were inserted when the split happened) and `K` is the numeric value of the promoted key.

Then run `verify.sh` to check your answers.

## Hints

- For order = 5, a node can hold at most `order - 1 = 4` keys.
- Insertion into a full node triggers a split.
- In a B+Tree split, the **right half** stays in the right child; the **first key of the right child** (the median) is copied up to the parent.
- With ascending insertions, keys are: 1, 2, 3, 4, 5, ...

## Verification

```bash
bash ~/.kube-dojo-work/database-storage-engines/01-btree-page-split/setup.sh
# ... insert keys and write answers.txt ...
bash verify.sh   # from the challenge directory
```
