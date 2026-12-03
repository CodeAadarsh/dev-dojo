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


## Debugging Embedding Quality

Most embedding problems are silent—queries return results, but the wrong ones—making these issues hard to spot without ground-truth evaluation.

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Semantically related docs rank below unrelated ones | Wrong model for the domain (e.g., generic model on code) | Benchmark domain-specific models; use `MTEB` leaderboard |
| Query returns nothing even with low threshold | Query prefix missing (E5/BGE-M3 require `query:` prefix) | Add `query:` prefix to query strings, `passage:` to documents |
| Embeddings for two identical strings differ | Tokenizer padding mismatch or model loaded twice with different configs | Pin `transformers` version; load model once |
| Similarity scores are all near 1.0 | Vectors not L2-normalised before dot product | Call `normalize_embeddings=True` or `F.normalize()` |
| Long documents score poorly | Input exceeds model's token limit; tail is silently truncated | Chunk documents to ≤ 512 tokens; use sentence-window chunking |
| Multilingual queries match only English docs | Monolingual model (e.g., `all-MiniLM`) used on multilingual corpus | Switch to multilingual model: `paraphrase-multilingual-MiniLM` or `multilingual-e5-large` |
| Embedding service OOM on large batches | Batch size too large for available VRAM | Reduce batch size; use `text-embeddings-inference` with `--max-batch-tokens` |
| Retrieval degrades after model upgrade | New model produces incompatible vector space | Re-embed entire corpus; never mix vectors from different models in one collection |

### Diagnose each

```bash
# Check if model is normalising embeddings
python3 -I -c "
from sentence_transformers import SentenceTransformer
import numpy as np
model = SentenceTransformer('BAAI/bge-base-en-v1.5')
emb = model.encode(['test'], normalize_embeddings=True)
print('L2 norm:', np.linalg.norm(emb[0]))  # should be ~1.0
"

# Measure NDCG@10 on a golden dataset with BEIR
pip install beir
python3 -I -c "
from beir import util
from beir.datasets.data_loader import GenericDataLoader
from beir.retrieval.evaluation import EvaluateRetrieval
# load your dataset, run retrieval, compare
"
```

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. What does L2 normalisation of an embedding vector do to cosine similarity calculations?
2. Why do E5 and BGE-M3 models require a `query:` prefix on queries and `passage:` on documents, while `all-MiniLM` does not?
3. A 2048-token document is passed to a model with a 512-token limit. What happens, and how do you fix it?
4. You switch from `all-MiniLM-L6-v2` to `bge-large-en-v1.5`. When must you re-embed the existing corpus?
5. Explain the difference between symmetric and asymmetric embedding tasks.
6. What is MRL (Matryoshka Representation Learning) and what trade-off does it enable?
7. A retrieval system uses dot product similarity. Under what condition is this equivalent to cosine similarity?
8. Name three factors that determine which embedding model to choose for a production system.
9. You are indexing medical literature with technical terminology. Why would a general-purpose embedding model underperform?

➡ Next: Module 2 — ANN Algorithms (`02-ann-algorithms.md`)