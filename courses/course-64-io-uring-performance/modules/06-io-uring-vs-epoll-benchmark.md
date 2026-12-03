# io_uring vs epoll Benchmarking: Methodology and SQPOLL

Benchmarking I/O subsystems is easy to do wrong. This module covers the correct methodology: controlling for CPU, measuring syscall overhead with strace, using wrk and fio correctly, reading latency percentiles, and understanding when SQPOLL achieves truly zero-syscall submission.

---

## What You Are Actually Measuring

Before running any benchmark, state your hypothesis:

| Question | Tool | What to measure |
|---------|------|----------------|
| Throughput at saturation | wrk / fio | Requests/sec or MB/s |
| Latency under load | wrk --latency / hdr histogram | p50, p99, p999 |
| Syscall overhead contribution | strace -c | Syscalls/sec, time in kernel |
| CPU efficiency | perf stat | Instructions per request, IPC |
| Context switches | /proc/<pid>/status | voluntary/involuntary ctxsw |

The most common mistake: measuring throughput on a laptop with one core, where the benchmark client and server share CPU. Use separate machines or containers pinned to separate CPUs.

---

## Benchmark Environment Setup

```bash
# Pin server to CPU 0, client to CPU 1
taskset -c 0 ./uring_server &
taskset -c 1 wrk http://localhost:8080/ -t1 -c100 -d10s

# Disable CPU frequency scaling
echo performance | tee /sys/devices/system/cpu/cpu*/cpufreq/scaling_governor

# Disable hyperthreading if running CPU-sensitive benchmarks
echo 0 > /sys/devices/system/cpu/cpu1/online  # disable HT sibling of cpu0

# Increase file descriptor limits
ulimit -n 65536
sysctl net.core.somaxconn=65535
sysctl net.ipv4.tcp_max_syn_backlog=65535
```

---

## wrk: HTTP Benchmarking

```bash
# Install
apt-get install wrk

# Basic: 10 seconds, 4 threads, 400 connections
wrk -t4 -c400 -d10s http://localhost:8080/

# With latency histogram
wrk -t4 -c400 -d10s --latency http://localhost:8080/

# Output interpretation:
# Latency   avg      stdev    max   +/-stdev
# (ms)     0.98ms   0.22ms  12.50ms  91.00%
#
# Requests/sec:  48234.56
# Transfer/sec:    5.72MB

# A "good" io_uring HTTP server:
# wrk -t1 -c1000 -d10s --latency http://localhost:8080/
# Latency p99 < 2ms, throughput > 100K req/s on a single core
```

---

## fio: I/O Throughput Benchmarking

```bash
# Random 4KB reads, queue depth 32, io_uring engine
fio --name=iouring_randread \
    --ioengine=io_uring \
    --iodepth=32 \
    --rw=randread \
    --bs=4k \
    --size=1g \
    --filename=/dev/nvme0n1 \
    --direct=1 \
    --runtime=30 \
    --time_based \
    --output-format=json

# Same benchmark with libaio for comparison
fio --name=libaio_randread \
    --ioengine=libaio \
    --iodepth=32 \
    --rw=randread \
    --bs=4k \
    --size=1g \
    --filename=/dev/nvme0n1 \
    --direct=1 \
    --runtime=30 \
    --time_based \
    --output-format=json

# Parse: jq '.jobs[0].read.iops' results.json
```

For fixed buffers:
```bash
fio --ioengine=io_uring \
    --registerfiles=1 \
    --fixedbufs=1 \
    ... (other flags)
```

---

## Counting Syscalls with strace

`strace` adds ~10x overhead — use it only on a single-thread test, not production:

```bash
# Count syscalls over 5 seconds
strace -c -p <server_pid> &
sleep 5
kill -INT %1

# Output:
# % time     seconds  usecs/call     calls    errors syscall
# ──────────────────────────────────────────────────────────
#  65.23    0.123456         3      41234            io_uring_enter
#  12.45    0.023456        23       1023            epoll_wait     (← comparison server)
#   8.11    0.015321         2       7660            recvfrom
#   6.21    0.011764         2       5882            sendto
```

For the epoll server: 3 syscalls per connection (epoll_wait + recv + send).
For the io_uring server: 1 io_uring_enter per batch of N operations.

Target: `io_uring_enter` calls/second should be 1–2 orders of magnitude lower than epoll's `epoll_wait` calls/second for the same load.

---

## SQPOLL: Zero-Syscall Submission

SQPOLL spawns `io_sq_thread` as a kernel thread that busy-polls the SQ ring:

```c
struct io_uring_params params = {
    .flags = IORING_SETUP_SQPOLL,
    .sq_thread_idle = 2000,   // sleep after 2000ms of idle (ms)
};
// Optional: pin to CPU 2
// params.flags |= IORING_SETUP_SQ_AFF;
// params.sq_thread_cpu = 2;

int ring_fd = io_uring_setup(256, &params);
struct io_uring ring;
// Use ring_fd to init liburing's ring structure manually, or:
io_uring_queue_init_params(256, &ring, &params);
```

After setup, never call `io_uring_enter` for submission — just advance `sq_tail`:

```c
struct io_uring_sqe *sqe = io_uring_get_sqe(&ring);
io_uring_prep_read(sqe, fd, buf, len, 0);
// io_uring_submit_and_wait() internally only does io_uring_enter for
// GETEVENTS (waiting for CQEs), never for submission
io_uring_submit_and_wait(&ring, 1);
```

### SQPOLL idle period

After `sq_thread_idle` milliseconds of no new SQEs, the kernel thread calls `schedule()` and goes to sleep. The next time you advance `sq_tail`, the kernel thread is asleep and you need a syscall to wake it:

```c
// Check if sq_thread is sleeping
if (*ring.sq.kflags & IORING_SQ_NEED_WAKEUP) {
    io_uring_enter(ring->ring_fd, 0, 0, IORING_ENTER_SQ_WAKEUP, NULL);
}
// liburing's io_uring_submit() handles this automatically
```

Set `sq_thread_idle` based on your workload: 1000ms for bursty workloads, 10000ms for steady streams.

---

## Latency Percentiles

Use HDR Histogram or wrk's `--latency` for accurate p99/p999:

```bash
wrk -t1 -c100 -d30s --latency http://localhost:8080/

# Output:
#   Latency Distribution
#      50%    0.98ms
#      75%    1.21ms
#      90%    1.56ms
#      99%    2.44ms
#     100%   15.23ms (worst)
```

The difference between epoll and io_uring shows most at p99 and p999, not p50:
- p50: both models are fast (data ready, one syscall)
- p99: epoll's scheduling jitter (waiting for EPOLLIN notification) compounds; io_uring's completion arrives directly
- p999: under load, epoll's thunder-herd on accept wakes all threads; io_uring multishot is single-threaded

---

## Interpreting strace Output for io_uring

```bash
# Full syscall trace with timing
strace -T -e io_uring_enter,io_uring_setup,io_uring_register ./server

# Example output:
# io_uring_setup(256, {flags=0, sq_entries=256, ...}) = 5 <0.000312>
# io_uring_register(5, IORING_REGISTER_BUFFERS, {...}, 8) = 0 <0.001234>
# io_uring_enter(5, 1, 0, 0, NULL) = 1 <0.000045>  # submit
# io_uring_enter(5, 0, 1, IORING_ENTER_GETEVENTS, NULL) = 1 <0.000234>  # wait

# With SQPOLL: no io_uring_enter for submission, only for wait:
# io_uring_enter(5, 0, 1, IORING_ENTER_GETEVENTS, NULL) = 1 <0.000189>
```

---

## Benchmark Comparison Template (result.json)

```json
{
  "epoll": {
    "req_per_sec": 45000,
    "latency_p50_ms": 1.2,
    "latency_p99_ms": 4.5,
    "syscalls_per_sec": 135000
  },
  "io_uring": {
    "req_per_sec": 98000,
    "latency_p50_ms": 0.9,
    "latency_p99_ms": 2.1,
    "syscalls_per_sec": 12000
  },
  "io_uring_sqpoll": {
    "req_per_sec": 115000,
    "latency_p50_ms": 0.7,
    "latency_p99_ms": 1.8,
    "syscalls_per_sec": 1800
  }
}
```

This is the format challenge 06 asks you to produce.

---

## Common Benchmarking Mistakes

1. **Measuring cold cache**: First run is always slower due to cold page cache and JIT warmup. Run for 30s, discard first 5s.

2. **Not matching connection counts**: epoll at 100 connections vs io_uring at 1 connection. Always compare same `-c` value.

3. **Small message sizes**: At 64-byte payloads, the HTTP overhead dominates. Test multiple payload sizes.

4. **Not accounting for nagle**: Enable `TCP_NODELAY` for latency tests:
   ```c
   int one = 1;
   setsockopt(fd, IPPROTO_TCP, TCP_NODELAY, &one, sizeof(one));
   ```

5. **Single measurement**: Run 3 times and take the median.

---

## Debugging Benchmark Results

| Symptom | Likely cause | Fix |
|---------|-------------|-----|
| wrk shows lower throughput for io_uring than epoll | Server and client on the same CPU core; CPU-sharing distorts the measurement | Pin server to CPU 0, client to CPU 1 with `taskset -c` |
| p99 latency is identical for io_uring and epoll | Payload too small or concurrency too low; both models are fast in this regime | Increase `-c` (connections) and use 1000+ concurrent connections for the difference to emerge |
| fio io_uring shows same IOPS as libaio | Workload is CPU-bound, not I/O-bound | Use `--iodepth=32` and ensure the test file is on a fast NVMe device with `--direct=1` |
| strace shows thousands of io_uring_enter calls/sec | SQEs are submitted one at a time with no batching | Accumulate multiple SQEs before calling `io_uring_submit`; use `io_uring_submit_and_wait` |
| SQPOLL: io_uring_enter still called for every submit | `io_sq_thread` went to sleep; `IORING_SQ_NEED_WAKEUP` not checked before advancing tail | Check `*ring.sq.kflags & IORING_SQ_NEED_WAKEUP` before each tail advance; call `io_uring_enter` with the wakeup flag |
| Benchmark warm-up not done: first 5 s shows outlier latency | Cold page cache and JIT compilation included in measurements | Discard first 5–10 seconds; check that p50 has stabilized before recording results |
| wrk shows higher req/s than the server can actually sustain | wrk is measuring connection reuse; server not closing connections fast enough | Use `Connection: close` in the response header or switch to `wrk2` for open-loop benchmarking |

### Diagnose each

```bash
# Measure syscall overhead for both server types
perf stat -e syscalls:sys_enter_io_uring_enter,syscalls:sys_enter_epoll_wait \
  -p <server_pid> sleep 10

# Check CPU frequency scaling (must be "performance" for benchmarking)
cat /sys/devices/system/cpu/cpu0/cpufreq/scaling_governor

# Verify CPU pinning
taskset -p <pid>  # shows CPU affinity mask

# Check if io_sq_thread is staying awake (a hit count means it ran)
bpftrace -e 'kprobe:io_sq_thread { @[comm] = count(); }' &
sleep 5; kill %1
```

---

## Checkpoint

You're ready for the next module when you can, without looking anything up:

1. Name at least four environmental controls you must set before running an I/O benchmark to get reproducible results.
2. Explain why the difference between io_uring and epoll shows up most at p99/p999 and not at p50 latency.
3. How do you use `strace -c` to measure the syscall overhead contribution of a server, and what ratio of io_uring_enter to epoll_wait calls should you expect at the same load?
4. Describe the SQPOLL idle/wake cycle: what happens after `sq_thread_idle` milliseconds, what flag signals it, and what syscall wakes the thread?
5. Write the `fio` command to benchmark io_uring vs libaio with 32 queue depth, 4 KB random reads, O_DIRECT on a device.
6. Name three common benchmarking mistakes and explain the specific distortion each introduces.
7. Interpret this result: `io_uring_enter` is called 50,000 times/second while handling 100,000 requests/second — is this well-batched or not, and how would you improve it?
8. What does `TCP_NODELAY` do for latency benchmarks and when must you set it?

➡ Next: Module 07 — Production io_uring: Tokio, Glommio, liburing, Security
