# Retrieval & RAG with LangChain

> **Module 02 · Course 51** — You already know what RAG *is* from course 11. This module is about the LangChain machinery that makes it composable: `Document`, the `Embeddings` interface, vector stores, the `Retriever` abstraction, and how LCEL wires all of it into one `Runnable` you can `.invoke()`, stream, and — crucially — unit-test with zero network calls.

In course 11 you built RAG by hand: embed, search, assemble, prompt, generate. LangChain doesn't change that pipeline — it gives each stage a uniform interface so the stages snap together with `|` and swap without rewriting the chain. The win is not magic: a retriever, a prompt, and a model all implement the same `Runnable` protocol, so a RAG chain is just function composition.

---

## The `Document`: the unit of retrieval

Everything in LangChain retrieval flows as `Document` objects — deliberately boring: text plus a metadata dict.

```python
from langchain_core.documents import Document

doc = Document(
    page_content="Pods are evicted under node memory pressure before CPU pressure.",
    metadata={"source": "runbook.md", "section": "eviction", "id": "doc-7"},
)

doc.page_content   # the text that gets embedded and shown to the model
doc.metadata       # arbitrary dict: source, ids, timestamps, filters
```

`page_content` is what the embedding model sees and what you inject into the prompt. `metadata` is everything else — and it is load-bearing: it carries the source ids you cite with, the fields you filter on, and the timestamps you expire stale facts by. Treat `metadata["source"]` as required, not optional. A chunk that reaches the model with no provenance can't be cited and can't be verified.

---

## Loading and splitting

Two stages turn raw files into `Document`s. **Loaders** (`langchain_community.document_loaders`, e.g. `TextLoader`, `PyPDFLoader`, `WebBaseLoader`) read files, URLs, or DBs and produce one or more `Document`s, stamping `metadata["source"]` for you. **Splitters** (`langchain_text_splitters`) cut those long documents into retrieval-sized chunks and *propagate the parent metadata to every child*.

```python
from langchain_text_splitters import RecursiveCharacterTextSplitter

splitter = RecursiveCharacterTextSplitter(
    chunk_size=512,      # target max characters per chunk
    chunk_overlap=64,    # characters shared between adjacent chunks (~12%)
    separators=["\n\n", "\n", ". ", " ", ""],  # try these in order
    add_start_index=True,  # records char offset in metadata["start_index"]
)

chunks = splitter.split_documents(docs)  # List[Document] -> List[Document]
```

`RecursiveCharacterTextSplitter` tries each separator in turn — paragraphs, then lines, then sentences, then words, then raw characters — only falling to a coarser split when a piece is still over `chunk_size`. This keeps semantic units intact far better than a fixed-width cut.

### Chunk size / overlap tradeoffs

| Parameter | Too small | Too large |
|-----------|-----------|-----------|
| `chunk_size` | Fragments lose context; the model gets sentence shards it can't synthesize | Embedding averages over many unrelated sentences — semantic signal diluted, recall drops, token budget burns |
| `chunk_overlap` | A fact split across a boundary is in neither chunk cleanly | Duplicated text inflates the index and returns near-identical neighbors, wasting your top-k slots |

Safe default: **512 chars, ~10–15% overlap**. This is a retrieval-recall knob, not a model knob — tune it by measuring recall on real queries, not by taste (see Debugging).

---

## Embeddings and vector stores

### The `Embeddings` interface

Every embedding provider implements the same two methods, so the rest of the stack never names a specific model:

```python
from langchain_core.embeddings import Embeddings

class Embeddings:
    def embed_documents(self, texts: list[str]) -> list[list[float]]: ...
    def embed_query(self, text: str) -> list[float]: ...
```

The split matters: `embed_documents` is batched for indexing; `embed_query` embeds the single incoming question. Some models prepend different instructions to each — honoring the interface gets you that for free. Swap `OpenAIEmbeddings` for `OllamaEmbeddings` for a fake, and nothing downstream changes.

### Vector stores

A `VectorStore` holds embedded `Document`s and answers nearest-neighbor queries. The methods you use 90% of the time:

```python
store.add_documents(docs)                    # embeds via embed_documents, indexes
store.similarity_search(query, k=4)          # embeds query, returns List[Document]
store.similarity_search_with_score(query, k=4)  # same, plus the distance per hit
```

| Store | Import | Use when |
|-------|--------|----------|
| `InMemoryVectorStore` | `langchain_core.vectorstores` | Tests, demos, tiny corpora — no deps, no persistence |
| FAISS | `langchain_community.vectorstores.FAISS` | Single-node, large in-RAM index, fast local ANN |
| Chroma | `langchain_chroma.Chroma` | Local persistence, metadata filtering, quick prototyping |
| pgvector | `langchain_postgres.PGVector` | Production: you already run Postgres and want RAG next to your data |

`InMemoryVectorStore` ships *inside* `langchain-core`, which is why it's the one you reach for in unit tests — zero install, deterministic, gone when the process exits.

```python
from langchain_core.vectorstores import InMemoryVectorStore

store = InMemoryVectorStore(embedding=my_embeddings)
store.add_documents(chunks)
hits = store.similarity_search("why was my pod evicted?", k=4)  # List[Document]
```

---

## The Retriever abstraction

Here is the conceptual leap that makes LangChain RAG composable. `similarity_search` returns documents, but it is not a `Runnable` — you cannot pipe it. A **retriever** is the `Runnable` wrapper around retrieval:

```python
retriever = store.as_retriever(search_kwargs={"k": 4})

docs = retriever.invoke("why was my pod evicted?")   # str -> List[Document]
```

Every retriever subclasses `BaseRetriever`, and `BaseRetriever` *is a* `Runnable[str, List[Document]]`. That one fact buys you `.invoke()`, `.batch()`, `.stream()`, the `async` variants, and — the point — the ability to place retrieval inside a chain with `|`.

A retriever doesn't have to be backed by a vector store — it's any object mapping a query string to `List[Document]`. That is exactly the seam you exploit for testing: hand-build one that returns fixed documents (see below).

---

## Building a RAG chain with LCEL

Now compose the pieces. The canonical LangChain RAG chain reads almost like its own data-flow diagram:

```python
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.runnables import RunnablePassthrough
from langchain_core.output_parsers import StrOutputParser


def format_docs(docs: list[Document]) -> str:
    return "\n\n".join(d.page_content for d in docs)


prompt = ChatPromptTemplate.from_messages([
    ("system",
     "Answer using ONLY the provided context. "
     "If the context is insufficient, say so. Do not invent facts."),
    ("human", "Context:\n\n{context}\n\nQuestion: {question}"),
])

rag_chain = (
    {"context": retriever | format_docs, "question": RunnablePassthrough()}
    | prompt
    | model
    | StrOutputParser()
)

answer = rag_chain.invoke("why was my pod evicted?")
```

Read the chain left to right as a pipeline over the input string:

```text
"why was my pod evicted?"  (str, flows into BOTH map branches)
        │
        ├── "context"  → retriever → List[Document] → format_docs → str
        └── "question" → RunnablePassthrough()                    → str
        │
        ▼
   {"context": "...", "question": "..."}   # dict fills the prompt template
        │
        ▼  prompt   → ChatPromptValue (messages)
        ▼  model    → AIMessage
        ▼  StrOutputParser → str (the answer text)
```

The dict literal at the head is the key trick. LCEL coerces a plain `dict` of runnables into a `RunnableParallel`: every value runs on the *same* input, and the results are collected into a dict. So the raw question string fans out to the retriever (which fetches and formats docs) and to `RunnablePassthrough` (which forwards it unchanged). The merged dict then populates the `{context}` and `{question}` slots in the prompt. The `|` operators *are* the wiring — no glue code.

> Note the literal braces: inside a `ChatPromptTemplate`, `{context}` and `{question}` are variables. A literal brace in your text must be doubled — `{{ }}` — or the template parser will treat it as a missing variable.

---

## Grounding and citations

A bare `format_docs` throws away provenance — the model sees text with no way to attribute it. Fix that by numbering sources in the formatted context and instructing the model to cite the numbers:

```python
def format_docs_with_citations(docs: list[Document]) -> str:
    blocks = []
    for i, d in enumerate(docs, start=1):
        src = d.metadata.get("source", "unknown")
        blocks.append(f"[{i}] (source: {src})\n{d.page_content}")
    return "\n\n".join(blocks)


CITE_SYSTEM = (
    "Answer using ONLY the numbered context passages below. "
    "After each claim, cite the passage number(s) it came from, e.g. [1] or [2][3]. "
    "If the context does not contain the answer, say 'I don't have enough context.' "
    "Never state a fact that is not supported by a cited passage."
)
```

The model then produces: `Pods are evicted under memory pressure before CPU pressure [1].` Two payoffs:

1. **Hallucination drops.** Requiring a citation per claim forces the model to tie each sentence back to retrieved text. A claim it can't cite is a claim it's inventing — and the instruction makes that visible instead of fluent-but-wrong.
2. **Verification becomes mechanical.** The user (or a downstream eval) can click `[1]` and check the source. Grounding without citations is unverifiable; you're trusting the model's word that it used the context.

Carry enough in `metadata` to resolve `[1]` back to a real document (source path, char offset, URL) and citations become clickable rather than decorative.

---

## Retrieval quality: the real bottleneck

The hard-won lesson: **in a RAG system that answers wrong, the model is rarely the problem — retrieval is.** If the right chunk never reaches the context, no model, however large, can answer from it. Spend your tuning budget here.

### Levers, in rough order of impact

| Lever | What it does | Watch out for |
|-------|--------------|---------------|
| `k` (number of docs) | More context = higher recall, lower precision | Too high buries the answer in noise and invites lost-in-the-middle; start at 4 |
| MMR vs similarity | MMR trades a little relevance for diversity among results | Pure similarity returns k near-duplicates of one passage — useless for multi-faceted questions |
| Metadata filtering | Pre-filters the search space by `metadata` | A wrong filter silently returns nothing; the chain then "has no context" |
| Re-ranking | A cross-encoder rescores candidates for precision | Adds a model hop; fetch ~20, rerank to ~5 |

**MMR** (Maximal Marginal Relevance) is a one-line switch and often the highest-leverage change for broad questions:

```python
retriever = store.as_retriever(
    search_type="mmr",
    search_kwargs={"k": 4, "fetch_k": 20, "lambda_mult": 0.5},
)
# fetch_k: candidates pulled before diversification
# lambda_mult: 1.0 = pure relevance, 0.0 = pure diversity
```

**Metadata filtering** scopes the search without a separate index:

```python
retriever = store.as_retriever(
    search_kwargs={"k": 4, "filter": {"section": "eviction"}},
)
```

**Re-ranking** (brief): retrieve a wide net cheaply with bi-encoder vector search, then rescore the top ~20 with a cross-encoder that reads each (query, chunk) pair together, and keep the top ~5. LangChain exposes this as a `ContextualCompressionRetriever` wrapping a base retriever — the point for now is that it's another `Runnable` seam, so it drops into the same chain unchanged.

---

## Testing RAG deterministically

A RAG chain has two non-deterministic, network-bound dependencies: embedding/vector search and the chat model. To unit-test the *chain logic* — does context flow into the prompt? does `format_docs` number sources correctly? does the chain handle empty retrieval? — replace both with fakes. No network, no API key, byte-identical output every run. This is exactly how the course's RAG challenge is wired, so internalize the pattern.

### A hand-built fake retriever

A retriever is just `Runnable[str, List[Document]]`. The smallest honest fake subclasses `BaseRetriever` and returns fixed documents:

```python
from typing import List
from langchain_core.documents import Document
from langchain_core.retrievers import BaseRetriever
from langchain_core.callbacks import CallbackManagerForRetrieverRun


class FakeRetriever(BaseRetriever):
    """Returns a fixed list of Documents regardless of the query."""
    docs: List[Document]

    def _get_relevant_documents(
        self, query: str, *, run_manager: CallbackManagerForRetrieverRun
    ) -> List[Document]:
        return self.docs
```

Because it's a real `BaseRetriever`, it is a real `Runnable` — it pipes into the chain exactly where the vector-store retriever did, with no other change.

### A fake chat model

`langchain-core` ships `FakeListChatModel`, which replays a fixed list of responses in order:

```python
from langchain_core.language_models import FakeListChatModel

model = FakeListChatModel(responses=["Pods evict under memory pressure first [1]."])
```

### The whole test, no network

```python
def test_rag_chain_grounds_and_cites():
    fake_docs = [
        Document(page_content="Memory pressure evicts pods before CPU pressure.",
                 metadata={"source": "runbook.md"}),
    ]
    retriever = FakeRetriever(docs=fake_docs)
    model = FakeListChatModel(responses=["Pods evict under memory pressure first [1]."])

    chain = (
        {"context": retriever | format_docs_with_citations,
         "question": RunnablePassthrough()}
        | prompt
        | model
        | StrOutputParser()
    )

    answer = chain.invoke("why was my pod evicted?")
    assert answer == "Pods evict under memory pressure first [1]."
```

The test is deterministic because both sources of randomness are gone: the retriever returns fixed docs, the model returns a scripted string. What you assert is the *wiring* — that the chain runs end to end and produces the string you scripted. To test `format_docs` precisely, call it directly on known `Document`s and assert the formatted text.

---

## Debugging

| Symptom | Likely cause | Fix |
|---------|--------------|-----|
| Answer is wrong but corpus clearly contains the fact | Retrieval miss — chunk never reached context | Print `retriever.invoke(q)` and inspect; raise `k`; check embedding model matches the index; add MMR or hybrid retrieval |
| `KeyError` / "missing variable context" from the prompt | Prompt template variable doesn't match the parallel dict keys, or a literal `{` wasn't doubled | Keys in `{"context": ..., "question": ...}` must equal the `{...}` names; escape literal braces as `{{ }}` |
| Retrieved docs are near-duplicates, question needs breadth | Pure similarity search returns k copies of one passage | Switch to `search_type="mmr"`; lower `lambda_mult` toward diversity |
| Model answers from training data, ignores context | Grounding instruction too weak; context buried | Strengthen system prompt ("ONLY the provided context"); reduce `k`; put the strongest chunk first |
| Model won't cite, or cites numbers not in context | `format_docs` didn't number sources, or citation instruction missing | Use the numbered `format_docs_with_citations` and require per-claim citations in the system prompt |
| Chain returns empty / "no context" unexpectedly | Metadata `filter` matches nothing | Run the retriever without the filter; verify `metadata` keys and values actually exist on indexed docs |
| Tests flaky or need an API key | Real embeddings/model left in the chain | Swap in `FakeRetriever` + `FakeListChatModel`; assert on scripted output |
| Garbage chunks (sentences cut mid-word) | `chunk_size` too small or bad `separators` | Raise `chunk_size`; keep `RecursiveCharacterTextSplitter` defaults; add overlap |

> **War story.** A team shipped a RAG assistant over an internal API spec and spent a week A/B-testing bigger chat models because answers were "vague." Swapping the model changed nothing. The actual bug was upstream: their splitter used `chunk_size=2000` with no overlap, so each endpoint's description was embedded alongside three unrelated endpoints — the embedding averaged into mush and the right chunk ranked fourth, outside their `k=3`. Dropping to `chunk_size=512`, `chunk_overlap=64`, `k=5` fixed it in an afternoon. **When RAG is wrong, instrument the retriever first — print what it returned before you blame generation.**

---

## Checkpoint

You can now:

- Construct a `Document` and explain why `metadata["source"]` is load-bearing for citations and filtering, not optional decoration.
- Split a corpus with `RecursiveCharacterTextSplitter` and justify a `chunk_size`/`chunk_overlap` choice in terms of the recall-vs-dilution tradeoff.
- Describe the `Embeddings` interface and why `embed_documents` and `embed_query` are separate methods, load documents into an `InMemoryVectorStore`, retrieve with `.similarity_search(k=...)`, and name when you'd reach for FAISS, Chroma, or pgvector instead.
- Explain why a retriever is a `Runnable[str, List[Document]]` and how `vectorstore.as_retriever(search_kwargs={"k": 4})` makes retrieval pipeable with `|`.
- Build a RAG chain with LCEL — `{"context": retriever | format_docs, "question": RunnablePassthrough()} | prompt | model | StrOutputParser()` — and trace the input string through the parallel map, prompt, model, and parser.
- Number sources in the formatted context so the model cites `[1]`, `[2]`, and explain why per-claim citations cut hallucination and make answers verifiable.
- Choose between similarity and MMR, apply a metadata filter, and articulate the "retrieval is the bottleneck, not the model" diagnostic.
- Unit-test a RAG chain offline with a hand-built `FakeRetriever` (subclassing `BaseRetriever`) and `FakeListChatModel`, and say exactly what makes the test deterministic.

➡ Next up: **Agents & Tools with LangGraph** — when one retrieval pass isn't enough and the model must decide *what* to fetch next.
