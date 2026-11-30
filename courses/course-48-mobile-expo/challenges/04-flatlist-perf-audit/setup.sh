#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/course-48/04-flatlist-perf-audit"
mkdir -p "$WORK_DIR/src"

# ── TransactionList.tsx (broken — the subject of the audit) ──────────────────
cat > "$WORK_DIR/src/TransactionList.tsx" << 'EOF'
// TransactionList.tsx — BROKEN (4 performance bugs — find them all)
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

// Bug 4: TransactionItem is NOT wrapped in React.memo.
// Every parent re-render causes every visible row to re-render,
// even when the transaction data hasn't changed.
function TransactionItem({ item, onPress }: { item: Transaction; onPress: (tx: Transaction) => void }) {
  return (
    // Bug 3: Inline style object — a new object is created on EVERY render of this component.
    // React Native cannot short-circuit style comparison (objects are compared by reference),
    // so the style is re-processed by the layout engine on every render.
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
      // Bug 1: Inline renderItem — arrow function created on every parent render.
      // FlatList receives a new function reference each time, invalidating its
      // internal memoization and triggering a full list re-render.
      renderItem={({ item }) => <TransactionItem item={item} onPress={onPress} />}
      // Bug 2: Missing keyExtractor — React falls back to using the array index as key.
      // On scroll or data mutation, React cannot match old items to new items,
      // causing unnecessary unmounts/mounts instead of updates.
      contentContainerStyle={{ paddingBottom: 20 }}
    />
  );
}
EOF

echo ""
echo "Setup complete!"
echo "Work directory: $WORK_DIR"
echo ""
echo "Study src/TransactionList.tsx — it has 4 performance bugs."
echo "When you have found them all, read solution.md to check your work and get the flag."
