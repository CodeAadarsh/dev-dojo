#!/usr/bin/env bash
# Verifier for "Schema Evolution: Safe vs Breaking".
# Checks answers.txt for exactly 3 correct breaking change letters.
set -uo pipefail

SLUG="06-schema-evolution-safe"
WORK="$HOME/.kube-dojo-work/course-45/$SLUG"
FLAG='KUBE{field_numbers_are_forever}'

fail() { echo "FAIL: $1"; exit 1; }

[ -d "$WORK" ] || fail "work directory missing — run setup.sh first"
[ -f "$WORK/answers.txt" ] || fail "answers.txt missing — run setup.sh first"

# Extract non-comment, non-empty lines and uppercase them
answers=$(grep -v '^#' "$WORK/answers.txt" | grep -v '^[[:space:]]*$' | tr 'a-z' 'A-Z' | tr -d ' ' | sort | tr -d '\n')

# Expect exactly 3 answers
count=$(grep -c -v '^#' "$WORK/answers.txt" | grep -v '^[[:space:]]*$' || true)
count=$(grep -v '^#' "$WORK/answers.txt" | grep -v '^[[:space:]]*$' | wc -l | tr -d ' ')
if [ "$count" -ne 3 ]; then
  fail "answers.txt must contain exactly 3 non-comment lines, found $count. Remove the placeholder X lines and add your 3 letters."
fi

# Validate letters
for letter in $(grep -v '^#' "$WORK/answers.txt" | grep -v '^[[:space:]]*$' | tr 'a-z' 'A-Z' | tr -d ' '); do
  case "$letter" in
    A|B|C|D|E|F) ;;
    *) fail "invalid answer '$letter' — must be one of A B C D E F" ;;
  esac
done

# The correct breaking changes are B, E, and F.
# B: Changing int32 → int64 for field 3 is a wire-type change (wire type 0 for both, BUT
#    the semantic encoding differs for large values and the field is semantically incompatible).
#    More critically, the rename from price_cents to price_usd changes meaning.
#    For the wire-format: int32 and int64 share wire type 0 but old clients reading a large
#    int64 value as int32 will truncate the high bits — breaking data.
# E: Reusing field number 8 for a new field (weight_grams int32) while the old field (sku string)
#    is still in use by old clients. Old clients encoding sku as string (wire type 2) and new
#    servers expecting int32 (wire type 0) at field 8 → unmarshal error or garbage data.
# F: Removing an enum value without reserved means old clients encoding PRODUCT_STATUS_DRAFT (3)
#    will produce a value the new server treats as unknown (0 / UNSPECIFIED in proto3). Existing
#    data with status=DRAFT is silently reinterpreted as UNSPECIFIED — data corruption.
CORRECT="BEF"

if [ "$answers" = "$CORRECT" ]; then
  echo ""
  echo "Correct! Breaking changes are B, E, and F."
  echo ""
  echo "All answers correct. Submit this flag in the platform:"
  echo ""
  echo "    $FLAG"
else
  echo "Incorrect. You answered: $(echo "$answers" | fold -w1 | tr '\n' ' ')"
  echo ""
  echo "Think carefully about:"
  echo "  - What happens when a field number is reused for a different type"
  echo "  - What happens when int32 and int64 disagree on the same field number"
  echo "  - What happens when enum values disappear without being reserved"
  echo "  - What is safe to add (new field numbers, new RPC methods)"
  fail "wrong answers — review the rubric and try again"
fi
