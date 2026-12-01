# Solution — Qdrant Payload-Filtered Search

## filter_search.py

```python
#!/usr/bin/env python3
import json, urllib.request, math, random

random.seed(0)
dim = 128

def rand_vec():
    v = [random.gauss(0, 1) for _ in range(dim)]
    n = math.sqrt(sum(x*x for x in v))
    return [x/n for x in v]

body = json.dumps({
    "vector": rand_vec(),
    "limit": 20,
    "filter": {
        "must": [
            {"key": "category", "match": {"value": "production"}}
        ]
    },
    "with_payload": True,
}).encode()

req = urllib.request.Request(
    "http://localhost:6333/collections/corpus/points/search",
    data=body,
    method="POST",
    headers={"Content-Type": "application/json"},
)

with urllib.request.urlopen(req) as resp:
    data = json.loads(resp.read())

results = data.get("result", [])
count = len(results)
print(f"Found {count} results with category=production")

for r in results[:3]:
    print(f"  id={r['id']}  score={r['score']:.4f}  category={r['payload']['category']}")

with open("/tmp/qdrant_count.txt", "w") as f:
    f.write(str(count))

print("Written count to /tmp/qdrant_count.txt")
```

## Steps

```bash
# save the script
cat > /tmp/filter_search.py << 'EOF'
<paste script above>
EOF

# copy into pod
kubectl cp /tmp/filter_search.py dojo-qdrant/qdrant-0:/tmp/filter_search.py

# run
kubectl -n dojo-qdrant exec qdrant-0 -- python3 /tmp/filter_search.py

# verify
bash challenges/03-qdrant-payload-filter/verify.sh
```

## Why This Works

The collection has 250 points with `category=production` (IDs 1, 5, 9, ... — every 4th point). The filter is applied inside the HNSW graph traversal in Qdrant (not as post-processing), so only production points are considered during search. With `limit=20`, we get the 20 closest production points to our random query.
