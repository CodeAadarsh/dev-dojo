# Solution — Challenge 07: Page Cache Detective

## Step 1: Enter the container

```bash
docker exec -it dojo-kernel-pagecache bash
```

## Step 2: Run free -h

```bash
free -h
```

Example output:
```
              total        used        free      shared  buff/cache   available
Mem:          7.8Gi       182Mi        20Mi         0B      7.6Gi      7.5Gi
```

The used column looks high relative to free, but `available` is large. The `buff/cache` column shows ~7.6GB — most of that is page cache.

Inside the container the numbers will be smaller but the pattern is the same: `free` is small, `buff/cache` is large (~150MB from the cache-bait file), `available` is much larger than `free`.

## Step 3: Examine /proc/meminfo

```bash
cat /proc/meminfo
```

Look for:
```
MemFree:           12288 kB     # very small
MemAvailable:    1638400 kB     # much larger
Cached:           153600 kB     # ~150MB page cache from /opt/cache-bait.bin
```

`Cached:` shows the page cache from reading `/opt/cache-bait.bin`. This is reclaimable — the kernel will drop it when a process needs memory.

## Step 4: Read the hint

```bash
cat /etc/dojo-memory-hint
```

## Step 5: Find the application's true footprint

```bash
PID=$(cat /run/app.pid)
echo "App PID: $PID"
cat /proc/$PID/status | grep -E 'VmRSS|RssAnon|RssFile|RssShmem'
```

Expected output:
```
VmRSS:     31232 kB
RssAnon:   30720 kB
RssFile:     512 kB
RssShmem:      0 kB
```

Interpretation:
- `VmRSS`: ~30MB total resident (this is what a naive observer would see)
- `RssAnon`: ~30MB anonymous — the `bytearray(30*1024*1024)` allocated in Python
- `RssFile`: ~0.5MB file-backed — Python runtime's shared libraries

The application is only using 30MB of real (non-reclaimable) memory. The other ~150MB visible in `free -h` output is the page cache, which costs nothing in terms of memory pressure.

## Step 6: Read the flag

```bash
cat /root/.dojo/psi-evidence.txt
```

Output:
```
KUBE{page_cache_is_not_your_app}
```

## Key insight

```
MemAvailable >> MemFree   =>  system is healthy, page cache is doing its job
RssAnon ~= 30MB           =>  application is using 30MB, not 180MB
Cached: ~150MB            =>  page cache from the 150MB file read
```

The on-call engineer should look at `MemAvailable`, not `MemFree`. The 95% alert was a false alarm caused by the wrong metric.
