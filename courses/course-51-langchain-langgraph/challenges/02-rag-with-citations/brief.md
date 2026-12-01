# Ground Answers with a RAG Chain

A support bot ships to production and immediately starts inventing refund policies that don't exist. The fix isn't a better model — it's **retrieval-augmented generation**: fetch the relevant policy docs first, stuff them into the prompt as context, and instruct the model to answer *only* from that context and cite its sources. A grounded answer can be checked; a hallucinated one can't.

In this challenge you build the heart of a RAG chain with LCEL: the context-formatting step and the wiring that injects retrieved documents into the prompt.

## Context

`setup.sh` plants:

```
~/.kube-dojo-work/02-rag-with-citations/
├── rag.py            # implement format_docs() and build_rag_chain()
└── tests/
    └── test_rag.py   # provides FixedRetriever, EchoChatModel, DOCS; 4 tests
```

The tests inject:
- a **`FixedRetriever`** that always returns two known `Document`s (deterministic — no embeddings, no network),
- a **`FakeListChatModel`** with a canned answer, and
- an **`EchoChatModel`** that returns whatever prompt it received — so a test can *prove* your chain actually fed the retrieved context to the model.

## Prerequisites

```bash
cd ~/.kube-dojo-work/02-rag-with-citations
python3 -m venv .venv && . .venv/bin/activate
pip install langchain-core langgraph pytest
```

## Mission

### 1. `format_docs(docs)`

Turn a `List[Document]` into a numbered, source-tagged string. Each entry is exactly:

```
[<n>] (source: <metadata['source']>) <page_content>
```

Number from 1. Join entries with a blank line (`\n\n`). Missing `source` → `"unknown"`.

### 2. `build_rag_chain(retriever, model)`

Return an LCEL chain wired as:

```python
{"context": retriever | format_docs, "question": RunnablePassthrough()}
    | prompt | model | StrOutputParser()
```

Use this exact `ChatPromptTemplate`:

- **system:** `Answer the question using ONLY the context. Cite sources as [n].\n\nContext:\n{context}`
- **human:** `{question}`

So `build_rag_chain(retriever, model).invoke("the question")` returns a `str`.

## The exact conditions `verify.sh` checks

| Test | What it asserts |
|------|-----------------|
| `test_format_docs_numbering` | two docs format to the exact `[1]…\n\n[2]…` block |
| `test_format_docs_missing_source` | a doc with no `source` renders `(source: unknown)` |
| `test_chain_returns_answer` | with a canned model, the chain returns the answer string |
| `test_context_is_grounded` | with the echo model, the output contains **both** the formatted context and the question — proof the retriever was wired in |

## Why grounding and citations matter

The dict at the head of the chain is a `RunnableParallel`: both branches receive the **same** input — the question string. The `retriever | format_docs` branch fetches documents and renders them; `RunnablePassthrough()` forwards the raw question. The prompt then interpolates `{context}` and `{question}`. If you forget to wire the retriever in, the model answers from parametric memory alone — exactly the hallucination you're trying to prevent. Numbered sources (`[1]`, `[2]`) let a human (or an evaluator) trace every claim back to a document, which is what makes a RAG answer *auditable* rather than merely plausible.

## Verify

```bash
bash courses/course-51-langchain-langgraph/challenges/02-rag-with-citations/verify.sh
```

All four tests green → flag printed.
