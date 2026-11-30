#!/usr/bin/env bash
set -euo pipefail

WORK_DIR="$HOME/.kube-dojo-work/database-storage-engines/01-btree-page-split"
mkdir -p "$WORK_DIR"

cat > "$WORK_DIR/btree.py" << 'PYEOF'
"""
B+Tree simulator with order=5 (max 4 keys per node, max 5 children per internal node).
Tracks split events so you can observe the split key and the insert count.
"""

ORDER = 5  # max children per node; max keys = ORDER - 1 = 4


class BNode:
    def __init__(self, is_leaf=True):
        self.keys = []
        self.values = []      # only used in leaf nodes
        self.children = []    # only used in internal nodes
        self.is_leaf = is_leaf
        self.next = None      # leaf-level linked list pointer

    def is_full(self):
        return len(self.keys) >= ORDER - 1


class BPlusTree:
    def __init__(self):
        self.root = BNode(is_leaf=True)
        self.split_log = []   # records (insert_number, split_key)
        self._insert_count = 0

    def insert(self, key):
        self._insert_count += 1
        result = self._insert_recursive(self.root, key)
        if result is not None:
            split_key, right_child = result
            new_root = BNode(is_leaf=False)
            new_root.keys = [split_key]
            new_root.children = [self.root, right_child]
            self.root = new_root
        return result is not None

    def _insert_recursive(self, node, key):
        if node.is_leaf:
            pos = 0
            while pos < len(node.keys) and node.keys[pos] < key:
                pos += 1
            node.keys.insert(pos, key)
            node.values.insert(pos, key)

            if node.is_full() and len(node.keys) > ORDER - 1:
                return self._split_leaf(node)
            return None
        else:
            pos = len(node.keys)
            for i, k in enumerate(node.keys):
                if key < k:
                    pos = i
                    break
            result = self._insert_recursive(node.children[pos], key)
            if result is None:
                return None
            split_key, right_child = result
            ins = 0
            while ins < len(node.keys) and node.keys[ins] < split_key:
                ins += 1
            node.keys.insert(ins, split_key)
            node.children.insert(ins + 1, right_child)
            if len(node.keys) > ORDER - 1:
                return self._split_internal(node)
            return None

    def _split_leaf(self, node):
        mid = len(node.keys) // 2
        split_key = node.keys[mid]

        right = BNode(is_leaf=True)
        right.keys = node.keys[mid:]
        right.values = node.values[mid:]
        right.next = node.next

        node.keys = node.keys[:mid]
        node.values = node.values[:mid]
        node.next = right

        self.split_log.append((self._insert_count, split_key))
        return split_key, right

    def _split_internal(self, node):
        mid = len(node.keys) // 2
        split_key = node.keys[mid]

        right = BNode(is_leaf=False)
        right.keys = node.keys[mid + 1:]
        right.children = node.children[mid + 1:]

        node.keys = node.keys[:mid]
        node.children = node.children[:mid + 1]

        self.split_log.append((self._insert_count, split_key))
        return split_key, right

    def search(self, key):
        node = self.root
        while not node.is_leaf:
            pos = len(node.keys)
            for i, k in enumerate(node.keys):
                if key < k:
                    pos = i
                    break
            node = node.children[pos]
        for k, v in zip(node.keys, node.values):
            if k == key:
                return v
        return None

    def print_split_log(self):
        for insert_num, sk in self.split_log:
            print(f"  insert #{insert_num}: split_key={sk}")


if __name__ == "__main__":
    tree = BPlusTree()
    print(f"B+Tree order={ORDER} (max {ORDER-1} keys per node)")
    print("Inserting keys 1..10 and observing splits:\n")
    for i in range(1, 11):
        split_happened = tree.insert(i)
        if split_happened:
            last = tree.split_log[-1]
            print(f"  key={i}: SPLIT at insert #{last[0]}, promoted key={last[1]}")
        else:
            print(f"  key={i}: no split")
    print(f"\nAll splits: {tree.split_log}")
PYEOF

echo "==> B-Tree simulator created at $WORK_DIR/btree.py"
echo ""
echo "Explore the simulator:"
echo "  python3 $WORK_DIR/btree.py"
echo ""
echo "Then write your answers:"
echo "  echo 'split_at_insert=N' > $WORK_DIR/answers.txt"
echo "  echo 'split_key=K'      >> $WORK_DIR/answers.txt"
