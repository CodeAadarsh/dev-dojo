# Solution: Hybrid Logical Clock

## Complete Implementation

```python
from typing import Callable, Tuple


class HLC:
    def __init__(self, pt_fn: Callable[[], int] = lambda: 0):
        self.pt_fn = pt_fn
        self.l = 0
        self.c = 0

    def send(self) -> Tuple[int, int]:
        l_new = max(self.l, self.pt_fn())
        if l_new == self.l:
            self.c += 1
        else:
            self.c = 0
        self.l = l_new
        return (self.l, self.c)

    def recv(self, l_msg: int, c_msg: int) -> Tuple[int, int]:
        l_new = max(self.l, l_msg, self.pt_fn())
        if l_new == self.l == l_msg:
            self.c = max(self.c, c_msg) + 1
        elif l_new == self.l:
            self.c += 1
        elif l_new == l_msg:
            self.c = c_msg + 1
        else:
            self.c = 0
        self.l = l_new
        return (self.l, self.c)

    def now(self) -> Tuple[int, int]:
        return (self.l, self.c)

    @staticmethod
    def compare(a: Tuple[int, int], b: Tuple[int, int]) -> int:
        if a[0] != b[0]:
            return -1 if a[0] < b[0] else 1
        if a[1] != b[1]:
            return -1 if a[1] < b[1] else 1
        return 0
```

## Decision Walkthrough

### Why `l` tracks the max physical time seen

`l` must advance monotonically and stay close to physical time. By taking `max(l, l_msg, pt())`, we ensure:
1. Local physical time advances `l` forward when real time progresses
2. Received messages from ahead-of-time nodes advance `l` to match them
3. `l` never goes backward (max is monotone)

### Why `c` resets to 0 when `l` advances

When `l` advances (a new physical time was observed), the new `l` value is itself a disambiguator. The counter `c` only needs to break ties among events at the same `l`. Setting `c = 0` when `l` advances prevents counter accumulation.

### The three cases in recv()

1. `l_new == l == l_msg`: Both clocks were at the same value, and real time hasn't moved ahead. We're in a causally-related sequence at the same millisecond. Take `max(c, c_msg) + 1` to advance past both.
2. `l_new == l > l_msg`: Our local `l` is ahead of the message's `l` and real time. The message is causally before us; just advance our counter.
3. `l_new == l_msg > l`: Message is ahead of our local `l`. Adopt message's `l` and advance from there: `c_msg + 1`.

## Production Pitfalls

1. **Overflow**: if `l` is stored as a millisecond Unix timestamp, it's safe for decades (uint64). If `c` is 16 bits, it overflows at 65535 consecutive events at the same millisecond — unlikely but add an overflow check.

2. **Maximum drift bound**: HLC guarantees `l ≤ pt() + ε` where ε is the maximum clock skew. If you receive a message with `l_msg >> pt()` (e.g., from a rogue clock), `l` could diverge wildly. Add a sanity check: if `l_msg > pt() + max_allowed_drift`, reject the message (or log an alert).

3. **CockroachDB's implementation**: CockroachDB's HLC uses nanoseconds and caps the logical counter at 2^20. If the counter exceeds the cap (which would indicate a livelock), it sleeps until real time advances. This prevents unbounded logical counter growth under pathological conditions.
