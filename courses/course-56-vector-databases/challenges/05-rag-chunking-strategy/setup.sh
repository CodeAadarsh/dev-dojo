#!/usr/bin/env bash
set -euo pipefail

WORK="$HOME/.kube-dojo-work/vector-databases/05-rag-chunking-strategy"
mkdir -p "$WORK"

# Generate the synthetic document
python3 -I - << 'PYEOF'
import os, random

work = os.path.expanduser("~/.kube-dojo-work/vector-databases/05-rag-chunking-strategy")

rng = random.Random(7)

sections = [
    ("Kubernetes Architecture",
     ["Kubernetes is an open-source container orchestration platform originally developed at Google.",
      "The control plane consists of the API server, etcd, controller manager, and scheduler.",
      "Worker nodes run the kubelet agent, kube-proxy, and a container runtime such as containerd.",
      "The API server is the central hub of communication between all Kubernetes components.",
      "etcd is a distributed key-value store that holds the cluster state persistently."]),
    ("Pod Scheduling",
     ["The Kubernetes scheduler selects the most suitable node for each unscheduled pod.",
      "It uses a two-phase process: filtering removes nodes that cannot run the pod, scoring ranks the remaining ones.",
      "Affinity and anti-affinity rules allow operators to control co-location of related workloads.",
      "Taints and tolerations prevent pods from being scheduled on nodes not configured for them.",
      "Resource requests and limits inform the scheduler about CPU and memory requirements."]),
    ("Vector Embeddings",
     ["A vector embedding maps discrete objects such as words or sentences to points in a continuous vector space.",
      "Models like sentence-transformers encode the semantic meaning of text into dense float vectors.",
      "The dimensionality of an embedding typically ranges from 128 to 4096 floating-point values.",
      "Cosine similarity measures the angle between two vectors and is the standard metric for text retrieval.",
      "After L2 normalisation, cosine similarity is equivalent to the dot product of the two vectors."]),
    ("HNSW Index",
     ["The Hierarchical Navigable Small World algorithm builds a multi-layer proximity graph over the dataset.",
      "The lowest layer contains all nodes; higher layers form a sparse skip-list for fast navigation.",
      "ef_construction controls how many candidates are considered during edge selection at build time.",
      "The M parameter sets the maximum number of bidirectional edges per node per layer.",
      "Query-time ef_search determines the beam width; higher values improve recall at the cost of latency."]),
    ("Retrieval-Augmented Generation",
     ["RAG augments a language model by retrieving relevant passages from an external knowledge base.",
      "The retriever encodes both the query and the corpus using the same embedding model.",
      "Top-k retrieved passages are injected into the prompt as context before the LLM generates a response.",
      "Retrieval quality is measured by recall@k: the fraction of true relevant passages in the top-k results.",
      "NDCG@10 provides a graded relevance score that accounts for the rank position of each relevant result."]),
    ("Hybrid Search",
     ["Hybrid search combines sparse retrieval with dense semantic retrieval for better coverage.",
      "BM25 excels at exact keyword matching but cannot handle synonymy or paraphrase.",
      "Dense retrieval using sentence embeddings captures semantic similarity but may miss exact terms.",
      "Reciprocal Rank Fusion merges ranked lists from multiple retrievers without score normalisation.",
      "A cross-encoder re-ranker can further refine the top-k candidates from hybrid retrieval."]),
    ("pgvector Extension",
     ["pgvector adds vector storage and ANN search capabilities to PostgreSQL.",
      "It supports two index types: ivfflat, which uses an inverted file structure, and hnsw.",
      "The ivfflat index partitions vectors into Voronoi cells at build time using k-means clustering.",
      "The number of lists should be approximately the square root of the row count for optimal performance.",
      "The hnsw index in pgvector supports incremental inserts and achieves better recall at high load."]),
    ("Qdrant Collections",
     ["Qdrant organises vectors into collections where each point has an ID, a vector, and a payload.",
      "Collections support named vectors so that one point can hold multiple embeddings of different types.",
      "Payload fields can be indexed as keyword, integer, float, or geo types for efficient filtering.",
      "The sparse vector support in Qdrant 1.7 enables BM25-style retrieval within the same collection.",
      "Batch upsert with a batch size of 256 is roughly ten times faster than inserting individual points."]),
    ("Weaviate Multi-Tenancy",
     ["Weaviate introduced multi-tenancy in version 1.20 to support SaaS use cases.",
      "Each tenant gets an isolated HNSW index within the same class, preventing cross-tenant data bleed.",
      "Tenants can be set to HOT status for in-memory access or COLD status to free RAM.",
      "Adding a new tenant is an API call; Weaviate allocates the shard automatically.",
      "Queries must specify the tenant name so that Weaviate routes them to the correct isolated index."]),
    ("Embedding Caching",
     ["Caching embeddings avoids redundant model inference for identical input texts.",
      "An in-process LRU cache is simple but does not persist across process restarts.",
      "A Redis-backed distributed cache allows multiple workers to share the same embedding store.",
      "The cache key should be a SHA-256 hash of the input text to handle arbitrary string inputs.",
      "Cache hit rate above 60% is a typical target; below that, the cache overhead may not be worthwhile."]),
    ("Dimensionality Reduction",
     ["Reducing embedding dimensionality lowers storage cost and speeds up ANN index traversal.",
      "PCA finds the linear subspace that preserves the most variance in the embedding distribution.",
      "Matryoshka Representation Learning trains models whose embeddings can be truncated without retraining.",
      "OpenAI text-embedding-3 models support truncation to 256 or 512 dimensions with minimal quality loss.",
      "UMAP produces non-linear 2D or 3D projections useful for visualisation but not for production retrieval."]),
    ("Production Monitoring",
     ["Embedding pipeline monitoring should track latency, throughput, cache hit rate, and retrieval quality.",
      "A sudden drop in retrieval hit rate on production queries often indicates an embedding model version mismatch.",
      "Prometheus histograms are well-suited to tracking embedding latency across different percentiles.",
      "Silhouette score computed on a random sample of corpus embeddings can detect domain shift over time.",
      "Dashboards should alert when p99 embedding latency exceeds 500 ms or vector search latency exceeds 50 ms."]),
    ("Kubernetes StatefulSets",
     ["A StatefulSet assigns each pod a stable identity and a dedicated PersistentVolumeClaim.",
      "Vector databases require stable storage because their on-disk indexes encode the full dataset.",
      "The headless service associated with a StatefulSet enables DNS-based peer discovery for clustering.",
      "Volume claim templates provision a separate PVC for each replica automatically.",
      "On pod restart, Qdrant and Weaviate load their persisted indexes from the PVC without re-indexing."]),
    ("Backup and Restore",
     ["Qdrant exposes a snapshots API that creates a consistent archive of a collection at a point in time.",
      "Snapshots are tar.gz files stored on the snapshots volume and can be uploaded to object storage.",
      "Restoring from a snapshot uploads the archive to a new collection via a multipart HTTP POST.",
      "pgvector indexes are backed up with standard pg_dump and restored with pg_restore.",
      "Weaviate supports backup to filesystem, S3, and GCS through its v1/backups REST endpoint."]),
    ("Security and Access Control",
     ["Kubernetes RBAC controls which service accounts and users can call which API verbs on which resources.",
      "Vector database pods should run as non-root with a read-only root filesystem where possible.",
      "Secrets containing database passwords or API keys must not be baked into container images.",
      "Network policies can restrict egress from embedding worker pods to only the vector database endpoint.",
      "TLS should be enabled on all inter-service communication, including gRPC ports on Qdrant."]),
    ("Real-Time Embedding Pipelines",
     ["A real-time embedding pipeline processes document creation events as they arrive.",
      "Kafka provides durable message queues with consumer group offsets for reliable at-least-once delivery.",
      "Workers consume batches of events, embed the text, and upsert the resulting vectors into the database.",
      "Manual Kafka offset commit after a successful upsert prevents loss if the worker crashes mid-batch.",
      "Scaling the consumer group horizontally increases embedding throughput proportionally up to the partition count."]),
    ("Chunking Strategy Comparison",
     ["Fixed-size chunking splits documents at regular token intervals regardless of sentence or paragraph boundaries.",
      "Sentence-level chunking groups complete sentences into windows of approximately N characters.",
      "Semantic chunking detects topical shifts by measuring embedding similarity between consecutive sentences.",
      "Hierarchical chunking indexes small child chunks for precision and retrieves the parent for LLM context.",
      "The optimal chunk size depends on the embedding model token limit and the LLM context window."]),
    ("Approximate Nearest Neighbour Theory",
     ["The curse of dimensionality means that in high-dimensional spaces, distances between random points converge.",
      "ANN algorithms exploit structure in the data distribution to avoid a full scan of all vectors.",
      "HNSW builds a navigable graph where greedy routing reaches the query neighbourhood in O(log N) steps.",
      "IVF-PQ compresses each vector into a short byte code using product quantisation for memory efficiency.",
      "ANNOY builds random projection trees that can be memory-mapped for disk-efficient read-heavy workloads."]),
    ("RAG Evaluation",
     ["Evaluating a RAG system requires both retrieval metrics and generation metrics.",
      "RAGAS computes faithfulness by checking whether each claim in the answer is grounded in retrieved context.",
      "Answer relevance measures whether the generated response addresses the user query.",
      "Context precision and recall measure whether the retrieved passages are relevant and complete.",
      "A golden QA dataset of 100 to 200 expert-labelled question-answer pairs is the standard evaluation corpus."]),
    ("Vector Database Selection",
     ["Choosing a vector database depends on scale, latency requirements, and operational familiarity.",
      "pgvector is the pragmatic choice for teams already operating PostgreSQL with datasets under ten million vectors.",
      "Qdrant offers superior payload filtering performance and native sparse vector support for hybrid retrieval.",
      "Weaviate provides schema-first design and built-in vectorizer modules for teams that prefer managed embeddings.",
      "At billion-scale, FAISS IVF-PQ deployed as a service or Milvus with distributed sharding become necessary."]),
    ("Sparse Vector Retrieval",
     ["SPLADE trains a transformer to produce sparse vectors where token weights are learned end-to-end.",
      "Unlike BM25, learned sparse models expand query terms to semantically related tokens.",
      "BGE-M3 produces dense, sparse, and ColBERT multi-vector representations from a single model pass.",
      "Sparse vectors are stored as (index, value) pairs and retrieved using an inverted index with dot product scoring.",
      "Combining learned sparse and dense vectors in RRF typically achieves the best retrieval scores on BEIR."]),
    ("ColBERT Late Interaction",
     ["ColBERT encodes each token in the query and each token in the document as a separate embedding.",
      "The relevance score is the sum of maximum cosine similarities between query tokens and document tokens.",
      "Late interaction avoids the O(N times d) cost of a cross-encoder while outperforming bi-encoders.",
      "RAGatouille provides a simple Python interface for indexing and retrieving with ColBERT.",
      "ColBERT indexes are larger than single-vector indexes because they store one vector per token per document."]),
    ("Embedding Model Selection",
     ["The choice of embedding model is the most impactful decision in a retrieval system.",
      "Models should be evaluated on a domain-specific benchmark rather than relying on MTEB scores alone.",
      "Asymmetric models like E5 and BGE require a prefix on queries and passages; skipping it degrades recall.",
      "For multilingual corpora, BGE-M3 and multilingual-e5 provide strong cross-lingual retrieval.",
      "Model size and inference cost must be balanced against retrieval quality for high-throughput production use."]),
    ("Context Window Management",
     ["The LLM context window is a finite resource that must be managed carefully in RAG pipelines.",
      "Re-ranking retrieved chunks by relevance and truncating to the top three to five reduces prompt token count.",
      "The lost-in-the-middle phenomenon means LLMs attend less to context placed in the centre of a long prompt.",
      "Placing the most relevant chunks at the beginning or end of the context maximises attention.",
      "For very long documents, map-reduce over sliding windows followed by synthesis is more reliable than single-pass."]),
    ("Batch Embedding Throughput",
     ["Batch size is the primary lever for embedding throughput when running inference on CPU.",
      "A batch size of 256 fits within typical CPU L3 cache for 384-dimensional sentence-transformer models.",
      "On GPU, larger batches of 512 to 2048 amortise the overhead of data transfer to device memory.",
      "Using ProcessPoolExecutor to parallelise across CPU cores can multiply throughput by the number of workers.",
      "The embedding model must be loaded inside each worker function to avoid fork-safety issues."]),
    ("Vector Index Memory Sizing",
     ["HNSW memory consumption grows linearly with the number of vectors and the M parameter.",
      "For one million vectors at 1536 dimensions and M equals 16, the HNSW graph requires approximately 1.5 gigabytes.",
      "Raw vector storage for the same dataset requires six gigabytes at float32 precision.",
      "Mmap-based storage pages vectors in from disk on demand, reducing resident memory at the cost of higher latency.",
      "Provision at least twice the data size in RAM for active workloads to avoid excessive page faults."]),
]

doc_lines = []
for title, sentences in sections:
    doc_lines.append(f"## {title}")
    doc_lines.append("")
    doc_lines.append("  ".join(sentences))
    doc_lines.append("")

document = "\n".join(doc_lines)

with open(os.path.join(work, "document.txt"), "w") as f:
    f.write(document)
print(f"Written document.txt ({len(document)} chars, {len(sections)} sections)")
PYEOF

# Write the chunker stub
cat > "$WORK/chunker.py" << 'PYEOF'
#!/usr/bin/env python3
"""
Implement semantic_chunks() below, then run this script to produce chunks.json.
"""
import re, json, os
import numpy as np

work = os.path.dirname(os.path.abspath(__file__))


def semantic_chunks(text: str, threshold: float = 0.70, min_chars: int = 100) -> list:
    """
    Split text into semantically coherent chunks.
    - Split into sentences on sentence-ending punctuation.
    - Embed each sentence with all-MiniLM-L6-v2.
    - Start a new chunk when consecutive sentence similarity < threshold AND
      current chunk has >= min_chars characters, keeping the last sentence as overlap.
    Returns a list of chunk strings.
    """
    # TODO: implement semantic chunking
    raise NotImplementedError("Implement semantic_chunks in chunker.py")


def main():
    with open(os.path.join(work, "document.txt")) as f:
        text = f.read()

    chunks = semantic_chunks(text)
    out = os.path.join(work, "chunks.json")
    with open(out, "w") as f:
        json.dump(chunks, f, indent=2)
    print(f"Written {len(chunks)} chunks to {out}")
    lens = [len(c) for c in chunks]
    print(f"Avg chunk length: {sum(lens)/len(lens):.0f} chars")
    print(f"Min: {min(lens)}  Max: {max(lens)}")


if __name__ == "__main__":
    main()
PYEOF
chmod +x "$WORK/chunker.py"

# Write quality checker
cat > "$WORK/verify_chunks.py" << 'PYEOF'
#!/usr/bin/env python3
import json, os, sys

work = os.path.dirname(os.path.abspath(__file__))
chunks_path = os.path.join(work, "chunks.json")

if not os.path.exists(chunks_path):
    print("FAIL: chunks.json not found — run chunker.py first", file=sys.stderr)
    sys.exit(1)

with open(chunks_path) as f:
    chunks = json.load(f)

if not isinstance(chunks, list) or len(chunks) == 0:
    print("FAIL: chunks.json is empty or not a list", file=sys.stderr)
    sys.exit(1)

n = len(chunks)
lens = [len(c) for c in chunks]
avg_len = sum(lens) / len(lens)

print(f"Chunk count  : {n}")
print(f"Avg length   : {avg_len:.1f} chars")
print(f"Min / Max    : {min(lens)} / {max(lens)}")

ok = True
if not (20 <= n <= 120):
    print(f"FAIL: chunk count {n} not in [20, 120]", file=sys.stderr)
    ok = False
if not (80 <= avg_len <= 600):
    print(f"FAIL: avg chunk length {avg_len:.1f} not in [80, 600]", file=sys.stderr)
    ok = False

if ok:
    print("PASS")
    sys.exit(0)
else:
    sys.exit(1)
PYEOF
chmod +x "$WORK/verify_chunks.py"

echo ""
echo "Work directory ready: $WORK"
echo "Files: document.txt, chunker.py (edit this), verify_chunks.py"
echo ""
echo "Edit chunker.py, then run:"
echo "  python3 $WORK/chunker.py"
echo "  python3 $WORK/verify_chunks.py"
