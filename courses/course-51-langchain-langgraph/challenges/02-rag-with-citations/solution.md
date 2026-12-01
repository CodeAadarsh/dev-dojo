# Solution — Ground Answers with a RAG Chain

## The complete `rag.py`

```python
from typing import List

from langchain_core.documents import Document
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.output_parsers import StrOutputParser
from langchain_core.runnables import Runnable, RunnablePassthrough


def format_docs(docs: List[Document]) -> str:
    return "\n\n".join(
        f"[{i}] (source: {d.metadata.get('source', 'unknown')}) {d.page_content}"
        for i, d in enumerate(docs, start=1)
    )


def build_rag_chain(retriever: Runnable, model: Runnable) -> Runnable:
    prompt = ChatPromptTemplate.from_messages(
        [
            (
                "system",
                "Answer the question using ONLY the context. "
                "Cite sources as [n].\n\nContext:\n{context}",
            ),
            ("human", "{question}"),
        ]
    )
    return (
        {"context": retriever | format_docs, "question": RunnablePassthrough()}
        | prompt
        | model
        | StrOutputParser()
    )
```

## Why each piece is correct

**`enumerate(docs, start=1)` for 1-based citation numbers.**
Citations are conventionally 1-based (`[1]`, `[2]`). `start=1` gives that without
off-by-one arithmetic. `.metadata.get("source", "unknown")` never raises on a
document that lacks the key — important because real loaders don't always set
`source`.

**The head dict is a `RunnableParallel`.**
LangChain coerces a plain `dict` of Runnables into a `RunnableParallel`. Both
values receive the **same** input (the question string from `.invoke()`):

```
"What is the capital of France?"
        │
        ├── retriever ──▶ [Document, Document] ──▶ format_docs ──▶ "[1] … \n\n[2] …"   → context
        └── RunnablePassthrough() ──────────────────────────────▶ "What is …?"         → question
                                     │
                                     ▼
                    {"context": "...", "question": "..."}
                                     │  prompt (fills {context}, {question})
                                     ▼
                              ChatPromptValue → model → StrOutputParser → str
```

**`RunnablePassthrough()` forwards the raw input.**
Without it, you'd have to thread the question through manually. Passthrough is
the idiomatic "keep this value as-is" node.

**The prompt keys must match the dict keys.**
`{context}` and `{question}` in the template bind to the dict's `"context"` and
`"question"`. A typo here is the single most common RAG-wiring bug — the template
raises a `KeyError` for a missing variable.

## How the grounding test proves correctness

`test_context_is_grounded` swaps in an `EchoChatModel` that returns the exact
prompt it was handed. Because the assertion finds both the formatted context
*and* the question in the output, we know the retriever's documents genuinely
reached the model — not just that *some* answer came back. This is the
unit-test equivalent of "show me the retrieved chunks in the trace," the first
thing you check when a RAG answer looks wrong.

## Production notes

- **Retriever is the bottleneck.** If the right document isn't in the top-`k`,
  no prompt wording saves you. Tune `k`, try MMR for diversity, filter on
  metadata, and consider a re-ranker before you touch the model.
- **Truncate long contexts.** Real documents overflow the context window; cap
  `format_docs` output or retrieve fewer, higher-quality chunks.
- **Enforce citations in eval.** A regression test that asserts every answer
  contains at least one `[n]` catches the model quietly drifting off-context.

## Apply and verify

```bash
cd ~/.kube-dojo-work/02-rag-with-citations
# paste the solution into rag.py, then:
.venv/bin/pytest tests/ -v
bash courses/course-51-langchain-langgraph/challenges/02-rag-with-citations/verify.sh
```
