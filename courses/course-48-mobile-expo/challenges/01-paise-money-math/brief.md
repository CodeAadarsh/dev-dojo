# Challenge 1 — Paise Money Math

## The Ticket

> **WealthPilot / Backend · PR #217 — `feat: add transaction-entry screen`**
>
> Reviewer comment from @backend-lead:
>
> "Line 84: `const displayAmount = transaction.amountPaise / 100;` — this is going to bite us.
> On iOS, `(10 + 20) / 100` returns `0.30000000000000004` and you're storing it in state as a float.
> Six months from now we'll have a ₹2 rounding error on someone's portfolio total.
>
> We agreed in the architecture doc: **INR is always integer paise end-to-end.** Display-only conversions happen at render time in a dedicated `formatPaise` function that uses string manipulation, not JS number formatting.
>
> Also — the grouping is wrong. `₹1,23,456.00` not `₹123,456.00`. That's Indian lakh notation.
> Western grouping is a UX bug for Indian users."

**Your task:** Implement `src/money.ts` — the canonical money utility for WealthPilot mobile. No floats. Integer paise. Proper Indian digit grouping.

---

## The Module: `src/money.ts`

You need to export five functions:

### `addPaise(a: number, b: number): number`
Add two paise amounts. Both inputs are integers; return an integer.

### `subtractPaise(a: number, b: number): number`
Subtract paise amounts. Both inputs are integers; return an integer.

### `multiplyPaise(amount: number, factor: number): number`
Multiply a paise amount by a factor (which may be a float, e.g. 1.5 for 1.5x).
Round the result to the nearest integer with `Math.round`.

```
multiplyPaise(100, 1.5) → 150   // ₹1 × 1.5 = ₹1.50
multiplyPaise(33, 3)   → 99    // NOT 99.00000001
```

### `formatPaise(paise: number): string`
Format an integer paise amount as a human-readable INR string with **Indian digit grouping**.

```
formatPaise(50)        → "₹0.50"
formatPaise(100)       → "₹1.00"
formatPaise(1000)      → "₹10.00"
formatPaise(100000)    → "₹1,000.00"       ← 1,000 rupees
formatPaise(10000000)  → "₹1,00,000.00"    ← 1 lakh
formatPaise(123456789) → "₹12,34,567.89"   ← Indian grouping!
```

Do NOT use `Intl.NumberFormat` — it is inconsistent across React Native versions and devices.
Implement the grouping with string manipulation.

**Indian grouping algorithm:**
- Split paise into `rupeeInt` (integer rupees) and `paisePart` (paise remainder).
- If `rupeeInt <= 999`: no commas.
- Otherwise: the rightmost group has **3 digits**, all groups to the left have **2 digits**.
  - `1234567` → last 3 = `"567"`, then pairs from right: `"34"`, `"12"` → `"12,34,567"`
  - `100000`  → last 3 = `"000"`, remaining `"100"` → pairs: `"00"`, `"1"` → `"1,00,000"`
- Always show 2 decimal places for paise (pad with leading zero if < 10).

### `parsePaise(formatted: string): number`
Parse a formatted INR string back to integer paise.

```
parsePaise("₹12,34,567.89") → 123456789
parsePaise("₹0.50")         → 50
parsePaise("₹1,000.00")     → 100000
```

Strip `₹` and commas, parse the decimal representation, multiply by 100, round.

---

## Setup

```bash
bash setup.sh
cd ~/.kube-dojo-work/course-48/01-paise-money-math
```

Edit `src/money.ts`. Run the sample tests at any time:

```bash
npm test
```

---

## Verification

```bash
bash verify.sh
```

The verifier runs a hidden test suite with 12 checks covering all five functions, including the Indian grouping edge cases. The flag is printed only when all checks pass.

---

## Checklist

- [ ] `addPaise` returns integer (no floats)
- [ ] `subtractPaise` returns integer
- [ ] `multiplyPaise` rounds with `Math.round`
- [ ] `formatPaise(50)` → `"₹0.50"`
- [ ] `formatPaise(100000)` → `"₹1,000.00"` (Western 3-digit group, correct)
- [ ] `formatPaise(10000000)` → `"₹1,00,000.00"` (Indian 2-digit group above thousands)
- [ ] `formatPaise(123456789)` → `"₹12,34,567.89"`
- [ ] `parsePaise` round-trips `formatPaise`
