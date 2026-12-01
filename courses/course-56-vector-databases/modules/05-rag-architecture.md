# Module 5 — RAG Architecture

## What is RAG?

Retrieval-Augmented Generation (RAG) is an architecture that injects retrieved context into a language model's prompt. Instead of relying on the LLM's parametric knowledge, the system retrieves relevant passages from an external knowledge base at query time.

```
User query
    │
    ▼
Embed query  ──────────────────────────────────────────────┐
    │                                                       │
    ▼                                                       │
Vector search over indexed corpus                          │
    │                                                       │
    ▼                                                       │
Top-k passages (chunks)                                    │
    │                                                       │
    ▼                                                       │
Assemble prompt: system + retrieved context + query  ◄─────┘
    │
    ▼
LLM generates answer grounded in retrieved context
```

The quality of RAG hinges almost entirely on retrieval quality. A perfect LLM cannot compensate for retrieving the wrong chunks.

## Chunking Strategies

Chunking is the process of splitting source documents into retrieval units. The right chunk size balances:
- Precision: small chunks → precise context, but may cut off needed surrounding text.
- Coverage: large chunks → more context, but dilute the semantic signal and waste context window.

### Fixed-Size Chunking

Split every N tokens (or characters) with an optional overlap:

```python
def fixed_chunks(text: str, chunk_size: int = 512, overlap: int = 64) -> list[str]:
    tokens = text.split()           # simplification; use a tokenizer in production
    chunks = []
    start = 0
    while start < len(tokens):
        end = min(start + chunk_size, len(tokens))
        chunks.append(" ".join(tokens[start:end]))
        start += chunk_size - overlap
    return chunks
```

Simple and fast. Weakness: splits mid-sentence, destroying the semantic unit of a sentence.

### Sentence-Level Chunking

Use a sentence tokeniser (NLTK, spaCy, or regex heuristics), then group sentences into windows:

```python
import re

def sentence_chunks(text: str, max_chars: int = 800, overlap_sents: int = 1) -> list[str]:
    sentences = re.split(r'(?<=[.!?])\s+', text.strip())
    chunks, current, current_len = [], [], 0
    for sent in sentences:
        if current_len + len(sent) > max_chars and current:
            chunks.append(" ".join(current))
            current = current[-overlap_sents:]  # keep last N sentences as overlap
            current_len = sum(len(s) for s in current)
        current.append(sent)
        current_len += len(sent)
    if current:
        chunks.append(" ".join(current))
    return chunks
```

Better semantic coherence. Sentences are the natural unit of meaning.

### Semantic Chunking

Split at points where the embedding similarity between consecutive sentences drops below a threshold (a "semantic break"):

```python
from sentence_transformers import SentenceTransformer
import numpy as np

model = SentenceTransformer("all-MiniLM-L6-v2")

def semantic_chunks(text: str, threshold: float = 0.75, min_chars: int = 200) -> list[str]:
    sentences = re.split(r'(?<=[.!?])\s+', text.strip())
    if len(sentences) < 2:
        return [text]
    embs = model.encode(sentences, normalize_embeddings=True)
    sims = (embs[:-1] * embs[1:]).sum(axis=1)   # consecutive cosine similarity

    chunks, current = [], [sentences[0]]
    for i, sim in enumerate(sims):
        if sim < threshold and sum(len(s) for s in current) >= min_chars:
            chunks.append(" ".join(current))
            current = [sentences[i + 1]]
        else:
            current.append(sentences[i + 1])
    if current:
        chunks.append(" ".join(current))
    return chunks
```

This produces variable-length chunks that respect topical boundaries. The tradeoff: requires running an embedding model at index time, making chunking significantly slower.

### Hierarchical / Parent-Child Chunking

Index small child chunks (high precision) but retrieve the parent chunk (larger context) for the LLM. Improves faithfulness without sacrificing recall precision:

```
Document
├── Section: "Introduction"      ← parent (1000 tokens)
│   ├── Chunk A (200 tokens)    ← indexed, searched
│   └── Chunk B (200 tokens)    ← indexed, searched
└── Section: "Results"
    ├── Chunk C (200 tokens)
    └── Chunk D (200 tokens)
```

When Chunk A is retrieved, inject the entire "Introduction" section into the prompt.

## Retrieval Quality Metrics

### Mean Reciprocal Rank (MRR)

MRR measures how highly the first relevant document is ranked, averaged over queries:

```
MRR = (1/|Q|) × Σ_q (1/rank_q)
```

Where `rank_q` is the position of the first relevant result for query q. If the relevant result is at rank 1: 1.0. At rank 2: 0.5. At rank 10: 0.1.

Good for question-answering where there is typically one correct answer.

```python
def mrr(actual_ranks: list[int]) -> float:
    return sum(1.0 / r for r in actual_ranks if r > 0) / len(actual_ranks)
```

### NDCG@k — Normalised Discounted Cumulative Gain

NDCG handles graded relevance (not just binary relevant/not-relevant):

```
DCG@k  = Σᵢ (2^relᵢ - 1) / log₂(i + 1)      # i from 1..k
NDCG@k = DCG@k / IDCG@k                        # IDCG = ideal DCG (perfect ranking)
```

Relevance labels: 0 (irrelevant), 1 (partially relevant), 2 (relevant), 3 (highly relevant). NDCG@10 >= 0.80 is a reasonable production target for semantic search.

```python
import numpy as np

def dcg(rels: list[int]) -> float:
    return sum((2**r - 1) / np.log2(i + 2) for i, r in enumerate(rels))

def ndcg(retrieved_rels: list[int], ideal_rels: list[int]) -> float:
    return dcg(retrieved_rels) / dcg(sorted(ideal_rels, reverse=True))
```

### Precision@k and Recall@k

```
Precision@k = |relevant docs in top-k| / k
Recall@k    = |relevant docs in top-k| / |total relevant docs|
```

For RAG, recall@k matters more than precision@k: you need to have retrieved the relevant passage in your top-k to have a chance of answering correctly.

### Hit Rate (HR@k)

Binary version of recall@k: 1 if the relevant document appears anywhere in top-k, 0 otherwise. Averaged over queries. Simpler to compute when you have only one ground-truth document per query.

## Context Window Management

LLMs have finite context windows. After retrieval you must decide how much context to include:

**Stuffing**: concatenate all k retrieved chunks and pass them together. Simple, but k=10 × 800 chars can exceed 8k tokens.

**Re-ranking + truncation**: re-rank retrieved chunks with a cross-encoder (Module 6), keep only the top 3–5, discard the rest.

**Lost in the middle problem** (Liu et al., 2023): LLMs perform best when relevant context is at the beginning or end of the prompt, not in the middle. Heuristic: sort retrieved chunks by relevance descending, interleave long and short chunks.

**Sliding window for long docs**: split the retrieved context into fixed windows, run inference separately per window, aggregate answers (map-reduce or chain-of-thought).

## Hybrid Retrieval for RAG

Combining sparse (BM25) and dense (embedding) retrieval yields better recall than either alone, especially for:
- Exact entity names (product IDs, model numbers, proper nouns) — BM25 wins.
- Paraphrases, synonyms, semantic questions — dense wins.

The merge step (Reciprocal Rank Fusion, see Module 6) combines ranked lists from both retrievers before passing context to the LLM.

## Evaluation: RAG-Specific Metrics

| Metric | Measures | Tool |
|--------|----------|------|
| Faithfulness | Is the answer grounded in retrieved context? | RAGAS |
| Answer relevance | Is the answer relevant to the question? | RAGAS |
| Context precision | Are retrieved docs relevant? | RAGAS |
| Context recall | Does retrieved context contain the answer? | RAGAS |
| Latency (p50/p99) | End-to-end query latency | Custom |

RAGAS (Retrieval Augmented Generation Assessment) uses an LLM-as-judge approach. Run evaluation on a golden QA dataset (50–200 question-answer pairs created by domain experts).

## Production Checklist

1. Embed queries at serving time — never cache query embeddings (queries are unique).
2. Cache chunk embeddings — they don't change until the document is updated.
3. Set a maximum chunk token count enforced by a tokeniser, not character count.
4. Store chunk metadata: source document ID, page number, chunk index — mandatory for citations.
5. Version your embedding model. Re-embed the entire corpus if you switch models.
6. Monitor retrieval hit rate on production traffic using relevance feedback signals (click-through, thumbs up/down).
7. Establish a minimum retrieval score threshold — below threshold, fall back to "I don't know" rather than hallucinating.
