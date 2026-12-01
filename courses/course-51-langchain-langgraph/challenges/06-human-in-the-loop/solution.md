# Solution — Pause for Approval with interrupt()

## The complete implementation

```python
from langgraph.types import interrupt, Command


def review(state: State) -> dict:
    decision = interrupt(
        {"question": "Approve expense?", "amount": state["amount"]}
    )
    status = "approved" if decision == "approve" else "rejected"
    return {"status": status, "trail": ["review"]}


def build_app(checkpointer):
    g = StateGraph(State)
    g.add_node("request", request)
    g.add_node("review", review)
    g.add_edge(START, "request")
    g.add_edge("request", "review")
    g.add_edge("review", END)
    return g.compile(checkpointer=checkpointer)      # interrupt() needs this
```

## Why each piece is correct

**`interrupt(payload)` is both the pause and the resume point.**
On the first run it raises an internal signal that suspends the graph and
surfaces `payload` to the caller as `out["__interrupt__"][0].value`. On resume
(`Command(resume=value)`) the *same* `interrupt(...)` call returns `value`. So a
single line does double duty — writing it is the entire human-in-the-loop API.

**The return value drives the branch.**
`decision == "approve"` → `"approved"`, anything else → `"rejected"`. The test
resumes with `"approve"` and `"deny"`, exercising both branches. The payload you
pass to `interrupt()` is advisory — it's what you show the human — while the
*resume* value is the human's answer coming back.

**`compile(checkpointer=checkpointer)` is mandatory here.**
Unlike an ordinary graph, this one cannot run without a checkpointer:
`interrupt()` must persist the pause so a later `Command(resume=...)` can reload
it. Omit the checkpointer and LangGraph raises immediately.

## The lifecycle, step by step

```
invoke({"amount": 500}, thread="t1")
  START → request                      status="pending", trail=["request"]
        → review → interrupt({...})     ⏸ PAUSE; checkpoint saved
  returns {... "__interrupt__": (Interrupt(value={"amount":500,...}),)}

      ── human reads the request, decides "approve" ──

invoke(Command(resume="approve"), thread="t1")
  reload checkpoint → re-enter review
        interrupt(...) RETURNS "approve"
        status="approved", trail=["review"]
        → END
  returns {"amount":500, "status":"approved", "trail":["request","review"]}
```

`get_state(config).next == ("review",)` while paused confirms the graph is
parked *before* finishing the review node — not done, just waiting.

## Approve / reject / edit patterns

| Human intent | Resume value | Node logic |
|--------------|--------------|------------|
| Approve | `Command(resume="approve")` | proceed |
| Reject | `Command(resume="deny")` | branch to a rejection path |
| Edit then approve | `Command(resume={"approve": True, "amount": 450})` | use the corrected value |

The resume value can be any JSON-serializable object, so "edit-and-continue" is
just a richer payload.

## Idempotency warning

Because the review node **re-runs from its top** on resume, any side effect
*before* the `interrupt()` call executes twice. Put irreversible actions
(charging the card, sending the email) *after* the gate, or guard them so the
second pass is a no-op. This is the same discipline as any checkpoint-resumable
node — persistence giveth durability, and taketh away "exactly once" unless you
design for it.

## Production shape

In a real service the two invokes are two HTTP requests, minutes or days apart:
the first returns the interrupt payload to a review UI; a reviewer clicks
Approve; your handler calls `invoke(Command(resume="approve"), thread=...)`. With
a `PostgresSaver` the paused graph survives deploys and restarts — the agent
genuinely waits for the human.

## Apply and verify

```bash
cd ~/.kube-dojo-work/06-human-in-the-loop
# paste review() and build_app() into approval.py, then:
.venv/bin/pytest tests/ -v
bash courses/course-51-langchain-langgraph/challenges/06-human-in-the-loop/verify.sh
```
