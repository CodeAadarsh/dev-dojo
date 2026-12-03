# Challenge 06 — io_uring vs epoll Benchmark

## Background

Both epoll and io_uring can serve HTTP requests. The question is: at what throughput and latency does io_uring pull ahead?

You are given two complete HTTP servers:
- `epoll_server.c` — edge-triggered epoll, non-blocking sockets
- `uring_server.c` — io_uring with single-shot accept (kernel-compatible back to 5.1)

Your task is to:
1. Build both servers
2. Run wrk against each for 10 seconds at 100 connections
3. Parse the req/sec from wrk output
4. Write results to `result.json`

---

## Setup

```bash
bash courses/course-64-io-uring-performance/challenges/06-io-uring-vs-epoll/setup.sh
cd ~/.kube-dojo-work/io-uring-performance/06-io-uring-vs-epoll/
make
```

## Running the benchmark

```bash
# Start epoll server on port 9081
./epoll_server &
EPOLL_PID=$!
sleep 0.3

# Benchmark epoll
EPOLL_RPS=$(wrk -t1 -c100 -d10s http://localhost:9081/ 2>&1 | grep 'Requests/sec' | awk '{print $2}')
kill $EPOLL_PID

sleep 0.3

# Start io_uring server on port 9082
./uring_server &
URING_PID=$!
sleep 0.3

# Benchmark io_uring
URING_RPS=$(wrk -t1 -c100 -d10s http://localhost:9082/ 2>&1 | grep 'Requests/sec' | awk '{print $2}')
kill $URING_PID

# Write results
cat > result.json <<EOF
{
  "epoll_req_per_sec": $EPOLL_RPS,
  "io_uring_req_per_sec": $URING_RPS
}
EOF
```

## Expected result.json format

```json
{
  "epoll_req_per_sec": 45000.0,
  "io_uring_req_per_sec": 98000.0
}
```

## Verifying

```bash
bash courses/course-64-io-uring-performance/challenges/06-io-uring-vs-epoll/verify.sh
```

The verifier checks:
- `result.json` is valid JSON with both fields
- Both values are > 100 req/s (sanity check)
- `io_uring_req_per_sec` >= `epoll_req_per_sec`
