#!/usr/bin/env bash
# Enforces the CONTENT_SPEC.md contract: required files and valid JSON.
set -uo pipefail
cd "$(dirname "$0")/../.."

fail=0
err() { echo "::error::$1"; fail=1; }

for course in courses/course-*/; do
  [ -f "$course/course.json" ] || { err "$course missing course.json"; continue; }
  python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$course/course.json" || err "$course/course.json invalid JSON"
  ls "$course"modules/*.md >/dev/null 2>&1 || err "$course has no modules/*.md"

  for ch in "$course"challenges/*/; do
    [ -d "$ch" ] || continue
    for f in challenge.json brief.md flag.sha256; do
      [ -f "$ch$f" ] || err "$ch missing $f"
    done
    for j in challenge.json hints.json; do
      if [ -f "$ch$j" ]; then
        python3 -c "import json,sys; json.load(open(sys.argv[1]))" "$ch$j" || err "$ch$j invalid JSON"
      fi
    done
    if [ -f "$ch/flag.sha256" ] && ! grep -Eq '^[0-9a-f]{64}\s*$' "$ch/flag.sha256"; then
      err "$ch/flag.sha256 is not a sha256 hex digest"
    fi
  done
done

exit $fail
