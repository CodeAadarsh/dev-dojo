# Module 1 — Embedding Fundamentals

## What is an Embedding?

An embedding is a dense, fixed-length vector of floating-point numbers that encodes the semantic meaning of an input (text, image, audio). Mathematically it is a function f: X → ℝᵈ where d is the dimensionality.

Two semantically similar inputs map to vectors that are close to each other in ℝᵈ, while dissimilar inputs map to distant vectors. The geometry of this space is what search, clustering, and RAG rely on.

## Vector Space Model

Every embedded item lives as a point in a high-dimensional Euclidean (or non-Euclidean) space. The key insight from the vector space model (VSM, Salton 1975): **direction encodes meaning, magnitude encodes confidence**.

### Similarity Metrics

**Cosine similarity** — measures the angle between two vectors; magnitude-invariant:

```
cos_sim(a, b) = (a · b) / (||a|| × ||b||)
```

Range: [-1, 1]. Used when you normalise embeddings to unit length first (which most modern models do). After L2-normalisation, cosine similarity equals the dot product.

**Dot product (inner product)** — not magnitude-invariant; faster to compute:

```
dot(a, b) = Σ aᵢbᵢ
```

If vectors are L2-normalised, dot product and cosine are identical. Many embedding models (OpenAI ada-002, E5) return unit-normalised vectors intentionally.

**Euclidean (L2) distance** — physical distance in ℝᵈ:

```
L2(a, b) = sqrt(Σ (aᵢ - bᵢ)²)
```

When vectors are unit-normalised: L2² = 2 - 2·cos_sim, so ranking by L2 and by cosine are equivalent. Use L2 when dealing with non-normalised magnitude-significant embeddings (e.g. image features).

**Manhattan (L1) distance** — sum of absolute differences; less common in NLP but used in certain approximate methods.

### Choosing the Right Metric

| Use case | Metric |
|----------|--------|
| Semantic similarity (text) | cosine / dot (after norm) |
| Image feature matching | L2 |
| Learned metric (e.g., bi-encoder trained on triplets) | check model card — usually dot |
| Sparse vectors (BM25-style) | dot product |

## Embedding Dimensions and Their Meaning

Dimension count d is a hyperparameter trading quality against cost:

| Model | d | Notes |
|-------|---|-------|
| text-embedding-ada-002 | 1536 | OpenAI; decent for most tasks |
| text-embedding-3-small | 1536 | OpenAI v3; Matryoshka truncatable |
| text-embedding-3-large | 3072 | Highest quality; expensive |
| sentence-transformers/all-MiniLM-L6-v2 | 384 | Fast, small, good baseline |
| sentence-transformers/all-mpnet-base-v2 | 768 | Quality step up from MiniLM |
| intfloat/e5-large-v2 | 1024 | Strong asymmetric retrieval |
| intfloat/e5-mistral-7b-instruct | 4096 | SOTA quality; needs GPU |
| BAAI/bge-m3 | 1024 | Multilingual; sparse + dense |

Higher d means: better semantic nuance, larger index size, slower ANN traversal. At 1536d × 1M vectors × float32 = 6 GB just for the raw vectors.

**Matryoshka Representation Learning (MRL)**: OpenAI v3 and some HuggingFace models support truncating to 256 or 512 dimensions with minimal quality loss — practical for cost-sensitive deployments.

## Model Families

### OpenAI ada-002 / text-embedding-3-*

Closed-source, API-only. text-embedding-3 models use MRL. They are strong all-rounders but create vendor lock-in and latency per call.

### Sentence-Transformers

Open-source bi-encoder models from UKPLab. Trained with multiple negatives ranking loss or contrastive loss on sentence pairs. The all-* series is symmetric (query and passage share the same encoder). Fast inference on CPU.

### E5 (Embeddings from bi-directional Encoder representations)

Microsoft's series. E5 models are asymmetric: prepend `"query: "` to queries and `"passage: "` to corpus documents. Skipping this prefix degrades recall by 5–15 points on MTEB benchmarks.

### BGE (BAAI General Embeddings)

Chinese Academy of Sciences. BGE-M3 supports three retrieval modes simultaneously: dense, sparse (learned BM25-like), and ColBERT multi-vector. This is the go-to for multilingual and hybrid search.

## Why Not Just Use TF-IDF?

TF-IDF produces sparse vectors (dimension = vocabulary size, ~100 k–1 M). Embeddings are dense, low-dimensional, and capture synonymy: "automobile" and "car" land in the same neighbourhood; with TF-IDF they are orthogonal. The tradeoff: exact keyword match (which TF-IDF handles perfectly) is a weakness of dense embeddings. Hybrid retrieval (Module 6) addresses this.

## Embedding Pipeline Architecture

```
Raw text
   │
   ▼
Preprocessing (lowercase, strip HTML, truncate > token limit)
   │
   ▼
Tokenization  (model-specific BPE/WordPiece)
   │
   ▼
Encoder forward pass  (transformer, 128–8192 token context)
   │
   ▼
Pooling  (CLS token | mean pooling | max pooling)
   │
   ▼
Optional: L2 normalisation
   │
   ▼
Dense float32 / float16 vector
```

**Token limit gotcha**: ada-002 supports 8191 tokens. sentence-transformers/all-MiniLM-L6-v2 supports only 256 tokens — text beyond that is silently truncated, destroying recall for long passages. Always read the model card.

## Practical: Generating Embeddings with sentence-transformers

```python
from sentence_transformers import SentenceTransformer
import numpy as np

model = SentenceTransformer("intfloat/e5-small-v2")

passages = [
    "passage: Kubernetes scheduler assigns pods to nodes.",
    "passage: Vector databases store high-dimensional embeddings.",
]
query = "query: How does Kubernetes decide where to run a pod?"

passage_embs = model.encode(passages, normalize_embeddings=True)
query_emb    = model.encode([query],  normalize_embeddings=True)

# cosine similarity == dot product after L2 norm
scores = (query_emb @ passage_embs.T).squeeze()
print(scores)  # [0.82, 0.21]  — first passage wins
```

## Key Takeaways

- Choose cosine or dot after L2-normalisation for text; L2 for images.
- Match embedding model to your language and domain — there is no universal winner.
- Higher dimensions cost storage and latency; MRL lets you trade both.
- Asymmetric models (E5, BGE-M3) require specific prefixes — getting this wrong silently degrades quality.
- Token limits differ wildly across models; chunk your text to fit.
