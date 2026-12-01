#!/usr/bin/env bash
# Plants the "RAG with Citations" starter into the work directory.
# Idempotent — overwrites stub and tests but does not delete .venv.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/02-rag-with-citations"
mkdir -p "$WORK/tests"

# ── rag.py skeleton ───────────────────────────────────────────────────────────
cat > "$WORK/rag.py" << 'PYEOF'
# rag.py — retrieval-augmented generation with LCEL
#
# Implement format_docs() and build_rag_chain(). The retriever and model are
# injected by the tests (a FixedRetriever returning known Documents, and either
# a FakeListChatModel with a canned answer or an EchoChatModel that echoes its
# prompt). No API key, no network.
#
# A RAG chain is just LCEL wiring:
#
#   {"context": retriever | format_docs, "question": RunnablePassthrough()}
#         | prompt | model | StrOutputParser()
#
# The dict runs both branches on the SAME input string (the question): the
# retriever fetches Documents and format_docs turns them into a numbered context
# block, while RunnablePassthrough forwards the raw question. The prompt then
# interpolates both {context} and {question}.

from typing import List

from langchain_core.documents import Document
from langchain_core.prompts import ChatPromptTemplate
from langchain_core.output_parsers import StrOutputParser
from langchain_core.runnables import Runnable, RunnablePassthrough


def format_docs(docs: List[Document]) -> str:
    """
    Turn retrieved Documents into a numbered, source-tagged context block.

    Number the documents starting at 1. Each line must be exactly:

        [<n>] (source: <metadata['source']>) <page_content>

    Separate entries with a blank line ("\n\n"). If a Document has no
    "source" metadata, use the literal "unknown".

    Example output for two docs:

        [1] (source: geo-fr) The capital of France is Paris.

        [2] (source: landmarks) The Eiffel Tower is in Paris.
    """
    raise NotImplementedError("Implement format_docs()")


def build_rag_chain(retriever: Runnable, model: Runnable) -> Runnable:
    """
    Build and return an LCEL RAG chain.

    Wiring:
      1. Fan the question out to {"context": retriever | format_docs,
         "question": RunnablePassthrough()}.
      2. Feed that dict into this ChatPromptTemplate (use these exact messages):
           system: "Answer the question using ONLY the context. "
                   "Cite sources as [n].\n\nContext:\n{context}"
           human:  "{question}"
      3. Run the model, then StrOutputParser().

    Called as: build_rag_chain(retriever, model).invoke("the question") -> str
    """
    raise NotImplementedError("Implement build_rag_chain()")
PYEOF

# ── tests/__init__.py ─────────────────────────────────────────────────────────
: > "$WORK/tests/__init__.py"

# ── tests/test_rag.py ─────────────────────────────────────────────────────────
cat > "$WORK/tests/test_rag.py" << 'PYEOF'
import os
import sys
from typing import List

sys.path.insert(0, os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

from langchain_core.documents import Document
from langchain_core.retrievers import BaseRetriever
from langchain_core.callbacks import CallbackManagerForRetrieverRun
from langchain_core.language_models.fake_chat_models import FakeListChatModel
from langchain_core.language_models.chat_models import BaseChatModel
from langchain_core.messages import AIMessage
from langchain_core.outputs import ChatResult, ChatGeneration

from rag import format_docs, build_rag_chain

DOCS = [
    Document(page_content="The capital of France is Paris.", metadata={"source": "geo-fr"}),
    Document(page_content="The Eiffel Tower is in Paris.", metadata={"source": "landmarks"}),
]


class FixedRetriever(BaseRetriever):
    """Deterministic retriever: always returns the same documents."""
    docs: List[Document]

    def _get_relevant_documents(
        self, query: str, *, run_manager: CallbackManagerForRetrieverRun
    ) -> List[Document]:
        return self.docs


class EchoChatModel(BaseChatModel):
    """Returns the concatenation of all prompt messages — proves the prompt
    (and therefore the retrieved context) actually reached the model."""

    @property
    def _llm_type(self) -> str:
        return "echo"

    def _generate(self, messages, stop=None, run_manager=None, **kwargs):
        text = "\n".join(m.content for m in messages)
        return ChatResult(generations=[ChatGeneration(message=AIMessage(content=text))])


def test_format_docs_numbering():
    out = format_docs(DOCS)
    assert out == (
        "[1] (source: geo-fr) The capital of France is Paris.\n\n"
        "[2] (source: landmarks) The Eiffel Tower is in Paris."
    ), f"got {out!r}"


def test_format_docs_missing_source():
    out = format_docs([Document(page_content="orphan")])
    assert out == "[1] (source: unknown) orphan", f"got {out!r}"


def test_chain_returns_answer():
    model = FakeListChatModel(responses=["The capital of France is Paris [1]."])
    chain = build_rag_chain(FixedRetriever(docs=DOCS), model)
    out = chain.invoke("What is the capital of France?")
    assert out == "The capital of France is Paris [1].", f"got {out!r}"


def test_context_is_grounded():
    # The echo model returns whatever prompt it received. If the chain wired the
    # retriever into {context}, the formatted docs AND the question must appear.
    chain = build_rag_chain(FixedRetriever(docs=DOCS), EchoChatModel())
    out = chain.invoke("What is the capital of France?")
    assert "[1] (source: geo-fr) The capital of France is Paris." in out, out
    assert "What is the capital of France?" in out, out
PYEOF

echo
echo "Work directory  : $WORK"
echo "Task            : implement format_docs() and build_rag_chain() in rag.py"
echo "                  so all 4 tests pass."
echo
echo "Prerequisites   :"
echo "  cd $WORK"
echo "  python3 -m venv .venv && . .venv/bin/activate"
echo "  pip install langchain-core langgraph pytest"
echo
echo "Run tests       : cd $WORK && .venv/bin/pytest tests/ -v"
echo "Verify + flag   : bash courses/course-51-langchain-langgraph/challenges/02-rag-with-citations/verify.sh"
