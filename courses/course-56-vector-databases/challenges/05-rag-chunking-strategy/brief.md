# Challenge 5 — Semantic Chunking for RAG

## Situation

Retrieval quality degrades when chunks are too small (lose context) or too large (dilute signal). Semantic chunking splits a document at topical boundaries rather than at fixed token counts, producing variable-length chunks that align with the natural structure of the text.

A 50-section technical document (`document.txt`) is in your work directory. Each section is 2–6 sentences covering a distinct topic.

## Task

Edit `chunker.py` in the work directory. Implement the `semantic_chunks()` function:

**Algorithm**:
1. Split the document into sentences (split on `. `, `! `, `? `).
2. Compute an embedding for each sentence.
3. For each pair of consecutive sentences, compute cosine similarity.
4. When similarity < `threshold` (default 0.70) AND the current chunk has at least `min_chars` (default 100) characters: start a new chunk, keeping the last sentence as overlap in the new chunk.
5. Otherwise: append the sentence to the current chunk.

**Output**: write the chunks as a JSON array to `chunks.json` in the work directory. Each element is a string.

## Work Directory

```
~/.kube-dojo-work/vector-databases/05-rag-chunking-strategy/
├── document.txt    # 50-section document
├── chunker.py      # YOUR TASK: implement semantic_chunks()
└── verify_chunks.py  # quality checker — do not modify
```

## Running

```bash
python3 ~/.kube-dojo-work/vector-databases/05-rag-chunking-strategy/chunker.py
# produces chunks.json
python3 ~/.kube-dojo-work/vector-databases/05-rag-chunking-strategy/verify_chunks.py
```

## Verification

```bash
bash challenges/05-rag-chunking-strategy/verify.sh
```

The verifier checks `chunks.json`:
- Chunk count: 20 <= n <= 120
- Average chunk length: 80 <= avg_len <= 600 characters

## Notes

- Use `sentence-transformers` for embeddings: `SentenceTransformer("all-MiniLM-L6-v2")`.
- Sentence splitting: `re.split(r'(?<=[.!?])\s+', text.strip())`.
- Cosine similarity of two unit-normalised vectors: dot product.
