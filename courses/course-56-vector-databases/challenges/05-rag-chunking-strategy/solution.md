# Solution — Semantic Chunking

## Implementation

```python
def semantic_chunks(text: str, threshold: float = 0.70, min_chars: int = 100) -> list:
    import re
    import numpy as np
    from sentence_transformers import SentenceTransformer

    model = SentenceTransformer("all-MiniLM-L6-v2")

    sentences = re.split(r'(?<=[.!?])\s+', text.strip())
    sentences = [s.strip() for s in sentences if s.strip()]

    if len(sentences) < 2:
        return [text]

    embs = model.encode(sentences, normalize_embeddings=True, batch_size=64, show_progress_bar=False)

    chunks = []
    current = [sentences[0]]

    for i in range(1, len(sentences)):
        sim = float(np.dot(embs[i - 1], embs[i]))
        current_text = " ".join(current)
        if sim < threshold and len(current_text) >= min_chars:
            chunks.append(current_text)
            current = [sentences[i - 1], sentences[i]]  # 1-sentence overlap
        else:
            current.append(sentences[i])

    if current:
        chunks.append(" ".join(current))

    return chunks
```

## Why Overlap?

Including the last sentence of the previous chunk at the start of the new chunk prevents "cut context": a sentence that ends one topic but references the previous topic provides continuity. Overlap of 1 sentence is usually sufficient; more overlap increases chunk length without much benefit.

## Threshold Tuning

- threshold=0.70: moderate — creates 40–70 chunks for this document.
- threshold=0.80: aggressive splitting — may create too many tiny chunks.
- threshold=0.60: conservative — fewer, larger chunks.

The verifier accepts chunk counts in [20, 120] with avg length in [80, 600]. The default threshold=0.70 and min_chars=100 comfortably satisfy these.

## Running the Full Script

```bash
python3 ~/.kube-dojo-work/vector-databases/05-rag-chunking-strategy/chunker.py
python3 ~/.kube-dojo-work/vector-databases/05-rag-chunking-strategy/verify_chunks.py
bash challenges/05-rag-chunking-strategy/verify.sh
```
