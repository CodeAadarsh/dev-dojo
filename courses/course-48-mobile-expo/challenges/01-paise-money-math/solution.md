# Solution — Paise Money Math

## The Key Insight

JavaScript floats fail Indian money math in two ways:

1. **Arithmetic drift** — `0.1 + 0.2 === 0.30000000000000004`. Storing paise as integers (`10 + 20 === 30`) eliminates this entirely.
2. **`Intl.NumberFormat` inconsistency** — React Native doesn't guarantee a consistent locale engine across Android/iOS versions. The Indian grouping (`en-IN`) works on some devices and falls back to Western grouping on others. String manipulation is the only safe path.

## Complete Solution

```typescript
// src/money.ts

export function addPaise(a: number, b: number): number {
  return a + b;
}

export function subtractPaise(a: number, b: number): number {
  return a - b;
}

export function multiplyPaise(amount: number, factor: number): number {
  return Math.round(amount * factor);
}

function formatWithIndianGrouping(n: number): string {
  const str = String(n);
  if (str.length <= 3) return str;

  const lastThree = str.slice(-3);
  const remaining = str.slice(0, -3);

  const groups: string[] = [];
  let i = remaining.length;
  while (i > 0) {
    groups.unshift(remaining.slice(Math.max(0, i - 2), i));
    i -= 2;
  }

  return groups.join(',') + ',' + lastThree;
}

export function formatPaise(paise: number): string {
  const rupeeInt = Math.floor(paise / 100);
  const paisePart = paise % 100;
  const paiseStr = String(paisePart).padStart(2, '0');
  const groupedRupees = formatWithIndianGrouping(rupeeInt);
  return `₹${groupedRupees}.${paiseStr}`;
}

export function parsePaise(formatted: string): number {
  const cleaned = formatted.replace('₹', '').replace(/,/g, '');
  return Math.round(parseFloat(cleaned) * 100);
}
```

## How the Indian Grouping Algorithm Works

Western grouping: `1,234,567` (groups of 3 from right).
Indian grouping: `12,34,567` (rightmost group = 3, all others = 2).

```
1234567
       └── lastThree = "567"
  1234 ←── remaining

remaining.length = 4, i = 4
  slice(2, 4) = "34" → groups = ["34"], i = 2
  slice(0, 2) = "12" → groups = ["12", "34"], i = 0

Result: "12" + "," + "34" + "," + "567" = "12,34,567"
```

For `100000` (1 lakh in rupees = `₹1,00,000.00`):
```
rupeeInt = 1000000 / ... wait — 100000 paise = 1000 rupees
rupeeInt = Math.floor(100000 / 100) = 1000

"1000":
  lastThree = "000"
  remaining = "1"
  i=1: slice(0,1) = "1" → groups = ["1"], i=-1
Result: "1,000"
```

For `10000000` paise = 1 lakh rupees:
```
rupeeInt = 100000
"100000":
  lastThree = "000"
  remaining = "100"
  i=3: slice(1,3) = "00" → groups = ["00"], i=1
  i=1: slice(0,1) = "1"  → groups = ["1","00"], i=-1
Result: "1,00,000"
```

## Why Not `Intl.NumberFormat`?

```typescript
// BROKEN on some Android devices:
new Intl.NumberFormat('en-IN').format(1234567)
// Returns "1,234,567" instead of "12,34,567" on old Hermes
```

The string-manipulation approach is O(n) on the number of digits and always correct.

## Common Mistakes

**Wrong: float arithmetic for display**
```typescript
const rupees = paise / 100; // 123456789 / 100 = 1234567.89 (fine here)
// But then: rupees.toFixed(2) produces "1234567.89" — no commas at all
```

**Wrong: Western grouping**
```typescript
// Groups of 3: "1,234,567.89" — incorrect for Indian context
```

**Wrong: missing padStart for paise**
```typescript
const paiseStr = String(5); // "5" not "05"
// formatPaise(500 + 5) would show "₹5.5" instead of "₹5.05"
```

---

Flag: `KUBE{money_is_integer_paise}`
