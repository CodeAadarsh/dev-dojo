# Solution: Unsafe Ring Buffer

## Implementation

```rust
pub fn push(&mut self, item: T) -> bool {
    if self.is_full() {
        return false;
    }
    let tail = (self.head + self.len) % self.capacity;
    // Safety: tail < capacity, so this pointer is in-bounds.
    // The slot at tail is uninitialized (by our invariant), so ptr::write
    // is correct — we must NOT use assignment (which would drop the old value).
    unsafe {
        ptr::write(self.buf.add(tail), item);
    }
    self.len += 1;
    true
}

pub fn pop(&mut self) -> Option<T> {
    if self.is_empty() {
        return None;
    }
    // Safety: head < capacity, the slot at head is initialized (by our invariant).
    // ptr::read copies the bytes out without running Drop on the slot.
    // We then advance head and decrement len, marking that slot as uninitialized.
    let item = unsafe { ptr::read(self.buf.add(self.head)) };
    self.head = (self.head + 1) % self.capacity;
    self.len -= 1;
    Some(item)
}

impl<T> Drop for RingBuffer<T> {
    fn drop(&mut self) {
        // Drop all live elements in-place first.
        // Safety: slots [head .. head+len) % capacity are initialized.
        for i in 0..self.len {
            let idx = (self.head + i) % self.capacity;
            unsafe { ptr::drop_in_place(self.buf.add(idx)); }
        }
        // Then free the allocation.
        if std::mem::size_of::<T>() != 0 {
            let layout = Layout::array::<T>(self.capacity).unwrap();
            unsafe { dealloc(self.buf as *mut u8, layout); }
        }
    }
}
```

## Why These Exact Functions

### `ptr::write` vs assignment

`ptr::write(ptr, val)` writes `val` to the memory at `ptr` **without reading or dropping the previous occupant**. This is correct for uninitialized memory — an assignment would attempt to drop the "previous value" at that address, which is garbage bytes.

### `ptr::read` vs dereference

`ptr::read(ptr)` copies the value out of `ptr` **without dropping it**. This is correct because the original slot is now logically uninitialized — we have transferred ownership to the caller. A dereference (`*ptr`) would copy the value but leave the original alive, causing a double-drop.

### Drop order

The `Drop` impl must drop live elements before freeing the buffer. If you free first, `drop_in_place` reads freed memory — use-after-free, caught by Miri.

## Why Miri Catches Bugs Here

Miri uses the stacked-borrows model to track which raw pointer operations are permitted at each point. If you:
- Read from an uninitialized slot: "using uninitialized data"
- Write to a slot and then write again without reading: "overwriting initialized value" (a potential memory leak)
- Call `dealloc` and then `drop_in_place`: use-after-free

All three are caught by `cargo +nightly miri test`.
