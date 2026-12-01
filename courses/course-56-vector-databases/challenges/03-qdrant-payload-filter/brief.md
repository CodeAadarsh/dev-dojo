# Challenge 3 — Qdrant Payload-Filtered Search

## Situation

Qdrant is deployed in the `dojo-qdrant` namespace. The `corpus` collection contains 1,000 vectors, each with a JSON payload including a `category` field that is one of: `production`, `staging`, `dev`, `test`.

Your task: perform a filtered vector search that returns only points where `category = "production"`, with `limit=20`. Write the result count into a Kubernetes ConfigMap so the verifier can check it.

## Setup

```bash
bash challenges/03-qdrant-payload-filter/setup.sh
```

## Task

Write a Python script called `filter_search.py` that:

1. Connects to Qdrant at `http://localhost:6333` (from inside the pod).
2. Searches the `corpus` collection with any query vector (e.g., all-zeros).
3. Applies a payload filter: `category = "production"`, `limit = 20`.
4. Prints the result count.
5. Creates (or patches) a Kubernetes ConfigMap `qdrant-result` in namespace `dojo-qdrant` with key `count` set to the number of results.

The script will run **inside the qdrant pod** where Qdrant's Python client is not available. Use Python's `urllib.request` (stdlib only) to call the Qdrant REST API.

Copy and run the script:

```bash
kubectl cp filter_search.py dojo-qdrant/qdrant-0:/tmp/filter_search.py
kubectl -n dojo-qdrant exec qdrant-0 -- python3 /tmp/filter_search.py
```

## Qdrant REST Endpoints

- Search: `POST http://localhost:6333/collections/corpus/points/search`
- Request body:

```json
{
  "vector": [0.0, 0.0, ..., 0.0],
  "limit": 20,
  "filter": {
    "must": [
      {"key": "category", "match": {"value": "production"}}
    ]
  },
  "with_payload": true
}
```

## Writing the ConfigMap from Inside the Pod

The qdrant pod has `kubectl` available. The script can write the ConfigMap using `subprocess`:

```python
import subprocess
count_str = str(len(results))
subprocess.run([
    "kubectl", "-n", "dojo-qdrant",
    "create", "configmap", "qdrant-result",
    "--from-literal=count=" + count_str,
    "--dry-run=client", "-o", "yaml"
], check=True, capture_output=True)
# then apply it with kubectl apply -f -
```

Or simply: write to `/tmp/count.txt` and the verifier will `kubectl exec cat` it.

Actually, the simplest approach: write the count to `/tmp/qdrant_count.txt` inside the pod. The verifier reads it via `kubectl exec`.

## Verification

```bash
bash challenges/03-qdrant-payload-filter/verify.sh
```
