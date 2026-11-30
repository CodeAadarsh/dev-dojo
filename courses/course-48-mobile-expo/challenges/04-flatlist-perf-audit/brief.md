# Challenge 4 — FlatList Performance Audit

## The Ticket

> **WealthPilot / Mobile · PR #301 — `feat: transactions screen`**
>
> Review comment from @mobile-lead:
>
> "I scrolled the transactions screen on a mid-range Android (Redmi Note 11) with 500 transactions.
> Frame rate drops to ~12fps. The Profiler shows the entire list re-rendering on every scroll event.
>
> I found the component below in `src/TransactionList.tsx`. It has **at least 4 performance bugs**.
> Please identify each one, explain why it causes unnecessary renders or layout thrash,
> and provide the fixed component."
>
> The component:

```tsx
// TransactionList.tsx — BROKEN (find the bugs)
import React from 'react';
import { FlatList, View, Text, TouchableOpacity } from 'react-native';

interface Transaction {
  id: string;
  merchant: string;
  amountPaise: number;
  categoryId: string | null;
}

interface TransactionListProps {
  transactions: Transaction[];
  onPress: (tx: Transaction) => void;
}

function TransactionItem({ item, onPress }: { item: Transaction; onPress: (tx: Transaction) => void }) {
  return (
    <TouchableOpacity
      style={{ padding: 16, backgroundColor: '#ffffff', marginBottom: 1, flexDirection: 'row', justifyContent: 'space-between' }}
      onPress={() => onPress(item)}
    >
      <View>
        <Text style={{ fontSize: 16, fontWeight: '600' }}>{item.merchant}</Text>
        <Text style={{ fontSize: 12, color: '#666666' }}>{item.categoryId ?? 'Uncategorized'}</Text>
      </View>
      <Text style={{ fontSize: 16, color: item.amountPaise > 0 ? '#22c55e' : '#ef4444' }}>
        {(item.amountPaise / 100).toFixed(2)}
      </Text>
    </TouchableOpacity>
  );
}

export function TransactionList({ transactions, onPress }: TransactionListProps) {
  return (
    <FlatList
      data={transactions}
      renderItem={({ item }) => <TransactionItem item={item} onPress={onPress} />}
      contentContainerStyle={{ paddingBottom: 20 }}
    />
  );
}
```

---

## Your Task

Identify all 4 bugs. For each:

1. Name the bug
2. Explain why it causes a performance problem
3. Show the fix

Then write the complete fixed component.

There is also a bonus correctness bug (not counted in the 4 performance bugs) — see if you spot it.

---

## Setup

```bash
bash setup.sh
```

This plants `TransactionList.tsx` in `~/.kube-dojo-work/course-48/04-flatlist-perf-audit/src/`.
Study it, identify the bugs, then check your analysis against `solution.md`.

---

## Hints (try without these first)

1. What does React Native's reconciler use to identify list items? What happens when it cannot?
2. When the parent re-renders, `renderItem` is a prop. Is it the same function reference each time?
3. How many new objects does each `style={{ ... }}` create per render? Does React Native's style system cache them?
4. When the parent re-renders (e.g. because `onPress` changes state), does `TransactionItem` re-render even if its props didn't change?

---

## This is a Discovery Challenge

There is no automated verifier. Work through the bugs, write the fixed component,
then reveal the flag in `solution.md`.
