# Solution — io_uring vs epoll Benchmark

## Steps

```bash
cd ~/.kube-dojo-work/io-uring-performance/06-io-uring-vs-epoll/
make

# 1. Benchmark epoll
./epoll_server &
EPOLL_PID=$!
sleep 0.5
EPOLL_RPS=$(wrk -t1 -c100 -d10s http://localhost:9081/ 2>&1 | grep 'Requests/sec' | awk '{print $2}')
kill $EPOLL_PID
wait $EPOLL_PID 2>/dev/null || true
sleep 0.3

# 2. Benchmark io_uring
./uring_server &
URING_PID=$!
sleep 0.5
URING_RPS=$(wrk -t1 -c100 -d10s http://localhost:9082/ 2>&1 | grep 'Requests/sec' | awk '{print $2}')
kill $URING_PID
wait $URING_PID 2>/dev/null || true

# 3. Write result.json
cat > result.json <<EOF
{
  "epoll_req_per_sec": $EPOLL_RPS,
  "io_uring_req_per_sec": $URING_RPS
}
EOF

cat result.json
```

## Expected output

```json
{
  "epoll_req_per_sec": 42000.5,
  "io_uring_req_per_sec": 89000.2
}
```

## Why io_uring is faster here

The epoll server uses: `epoll_wait` → `accept4` → `read` → `write` → `close` = 5 syscalls per connection.

The io_uring server uses: `io_uring_enter` (combined submit+wait for N operations batched) = 1 syscall per N operations.

At 100 connections, the batching effect is significant. The io_uring server also avoids the fd reference count contention (`fdget`) since it processes one connection at a time in a single thread.

## Note on results variance

Results vary significantly based on:
- CPU speed (benchmark server and client on same machine — expect shared CPU contention)
- Kernel version (newer kernels have faster io_uring paths)
- Background load

If io_uring is slower than epoll in your run, possible causes:
1. The io_uring server in the scaffold does one `io_uring_submit` per operation (not batched)
2. Single-shot accept re-arms after every connection (overhead similar to epoll)
3. The machine has only one core and the benchmark client + server share it

For a fairer comparison, run server on CPU 0 (`taskset -c 0`) and wrk on CPU 1 (`taskset -c 1`).

## Flag

`KUBE{io_uring_beats_epoll_at_scale}`
