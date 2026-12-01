#!/usr/bin/env bash
# Setup for challenge 04-unsafe-ring-buffer
set -euo pipefail

SLUG="04-unsafe-ring-buffer"
WORK="$HOME/.kube-dojo-work/rust-cloud-native/$SLUG"
mkdir -p "$WORK/src"

cat > "$WORK/Cargo.toml" << 'EOF'
[package]
name = "unsafe-ring-buffer"
version = "0.1.0"
edition = "2021"
EOF

cat > "$WORK/src/lib.rs" << 'EOF'
use std::alloc::{alloc, dealloc, Layout};
use std::ptr;

/// A fixed-capacity, single-threaded ring buffer.
/// Internally uses a raw heap allocation (no Vec).
///
/// Layout invariants (maintain these in your implementation):
///   - `buf` points to an allocation of `capacity * size_of::<T>()` bytes,
///     aligned to `align_of::<T>()`.
///   - Elements at indices `[head .. head+len) % capacity` are initialized.
///   - Elements outside that range are uninitialized.
///   - `len <= capacity` always.
pub struct RingBuffer<T> {
    buf: *mut T,
    capacity: usize,
    head: usize,  // index of the next item to pop
    len: usize,   // number of live items
}

impl<T> RingBuffer<T> {
    /// Creates a new ring buffer with the given capacity.
    /// Panics if capacity is 0.
    pub fn new(capacity: usize) -> Self {
        assert!(capacity > 0, "capacity must be > 0");
        // Safety: size > 0 (capacity > 0, size_of::<T>() may be 0 — handle that edge case).
        let buf = if std::mem::size_of::<T>() == 0 {
            // For ZSTs, use a dangling non-null pointer — no allocation needed.
            std::ptr::NonNull::dangling().as_ptr()
        } else {
            let layout = Layout::array::<T>(capacity).expect("layout overflow");
            let ptr = unsafe { alloc(layout) } as *mut T;
            assert!(!ptr.is_null(), "allocation failed");
            ptr
        };
        RingBuffer { buf, capacity, head: 0, len: 0 }
    }

    /// Returns the number of items currently in the buffer.
    pub fn len(&self) -> usize { self.len }

    /// Returns true if the buffer has no items.
    pub fn is_empty(&self) -> bool { self.len == 0 }

    /// Returns true if the buffer is full.
    pub fn is_full(&self) -> bool { self.len == self.capacity }

    /// Pushes an item into the tail of the buffer.
    /// Returns false (without storing) if the buffer is full.
    pub fn push(&mut self, item: T) -> bool {
        todo!("implement push: write `item` to the slot at (head + len) % capacity using ptr::write")
    }

    /// Removes and returns the item at the head of the buffer.
    /// Returns None if the buffer is empty.
    pub fn pop(&mut self) -> Option<T> {
        todo!("implement pop: read the item at head using ptr::read, advance head, decrement len")
    }
}

impl<T> Drop for RingBuffer<T> {
    fn drop(&mut self) {
        todo!("implement Drop: drop all live items (ptr::drop_in_place) then dealloc the buffer")
    }
}

// Safety: RingBuffer does not share state between threads; exclusive access
// is enforced by &mut. Single-threaded use only in this challenge.
unsafe impl<T: Send> Send for RingBuffer<T> {}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn test_push_pop_basic() {
        let mut rb = RingBuffer::new(4);
        assert!(rb.push(10u32));
        assert!(rb.push(20u32));
        assert_eq!(rb.pop(), Some(10u32));
        assert_eq!(rb.pop(), Some(20u32));
        assert_eq!(rb.pop(), None);
    }

    #[test]
    fn test_capacity_enforcement() {
        let mut rb = RingBuffer::new(3);
        assert!(rb.push(1u32));
        assert!(rb.push(2u32));
        assert!(rb.push(3u32));
        assert!(!rb.push(4u32), "push should return false when full");
        assert_eq!(rb.len(), 3);
    }

    #[test]
    fn test_wrap_around() {
        let mut rb = RingBuffer::new(4);
        for i in 0u32..4 { rb.push(i); }
        assert_eq!(rb.pop(), Some(0u32));
        assert_eq!(rb.pop(), Some(1u32));
        // Now push 2 more — the buffer wraps around internally
        assert!(rb.push(10u32));
        assert!(rb.push(20u32));
        assert_eq!(rb.pop(), Some(2u32));
        assert_eq!(rb.pop(), Some(3u32));
        assert_eq!(rb.pop(), Some(10u32));
        assert_eq!(rb.pop(), Some(20u32));
        assert_eq!(rb.pop(), None);
    }

    #[test]
    fn test_fifo_order() {
        let mut rb = RingBuffer::new(8);
        let items: Vec<u32> = (0..8).collect();
        for &i in &items { rb.push(i); }
        for &expected in &items {
            assert_eq!(rb.pop(), Some(expected));
        }
    }

    #[test]
    fn test_drop_runs_destructors() {
        use std::sync::Arc;
        use std::sync::atomic::{AtomicUsize, Ordering};

        let counter = Arc::new(AtomicUsize::new(0));

        struct DropTracker(Arc<AtomicUsize>);
        impl Drop for DropTracker {
            fn drop(&mut self) { self.0.fetch_add(1, Ordering::SeqCst); }
        }

        {
            let mut rb = RingBuffer::new(4);
            rb.push(DropTracker(counter.clone()));
            rb.push(DropTracker(counter.clone()));
            rb.push(DropTracker(counter.clone()));
            // drop one manually
            let _ = rb.pop();
            // rb goes out of scope here — remaining 2 items must be dropped
        }
        assert_eq!(counter.load(Ordering::SeqCst), 3, "all 3 DropTrackers must have been dropped");
    }

    #[test]
    fn test_interleaved_push_pop() {
        let mut rb = RingBuffer::new(2);
        rb.push(1u32);
        assert_eq!(rb.pop(), Some(1));
        rb.push(2u32);
        rb.push(3u32);
        assert_eq!(rb.pop(), Some(2));
        assert_eq!(rb.pop(), Some(3));
        assert_eq!(rb.pop(), None);
    }
}
EOF

echo "Setup complete: $WORK"
echo "Implement push, pop, and Drop in src/lib.rs"
echo "Run: cargo test && cargo +nightly miri test"