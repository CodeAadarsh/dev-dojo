#!/usr/bin/env bash
# Plants the GC Pause Detective evidence files.
# Idempotent — re-running overwrites evidence files.
set -euo pipefail

WORK="$HOME/.kube-dojo-work/course-41/05-gc-pause-detective"
mkdir -p "$WORK"

# ── gc.log ─────────────────────────────────────────────────────────────────────
cat > "$WORK/gc.log" << 'GCEOF'
[0.350s][info][gc] Using G1
[0.351s][info][gc,heap] Heap region size: 4M
[0.352s][info][gc,heap] Initial heap size: 536870912 (512M)
[1.201s][info][gc] GC(1) Pause Young (Normal) (G1 Evacuation Pause) 48M->12M(512M) 11.234ms
[2.108s][info][gc] GC(2) Pause Young (Normal) (G1 Evacuation Pause) 60M->14M(512M) 12.100ms
[3.009s][info][gc] GC(3) Pause Young (Normal) (G1 Evacuation Pause) 62M->15M(512M) 11.980ms
[4.001s][info][gc] GC(4) Pause Young (Normal) (G1 Evacuation Pause) 64M->15M(512M) 12.455ms
[4.891s][info][gc] GC(5) Pause Young (Normal) (G1 Evacuation Pause) 63M->14M(512M) 11.102ms
[5.782s][info][gc] GC(6) Pause Young (Normal) (G1 Evacuation Pause) 62M->14M(512M) 10.998ms
[6.673s][info][gc] GC(7) Pause Young (Normal) (G1 Evacuation Pause) 64M->15M(512M) 11.345ms
[7.112s][info][gc] GC(8) Pause Young (Normal) (G1 Evacuation Pause) 128M->24M(512M) 18.234ms
[8.001s][info][gc] GC(9) Pause Young (Normal) (G1 Evacuation Pause) 62M->14M(512M) 11.556ms
[8.102s][info][gc] GC(10) Pause Young (Concurrent Start) (G1 Humongous Allocation) 256M->48M(512M) 142.891ms
[8.104s][info][gc,marking] GC(10) Concurrent Mark Cycle
[8.209s][info][gc] GC(11) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.002ms
[9.012s][info][gc] GC(12) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.102ms
[9.891s][info][gc] GC(13) Pause Young (Normal) (G1 Evacuation Pause) 62M->13M(512M) 11.223ms
[10.001s][info][gc] GC(14) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.100ms
[10.902s][info][gc] GC(15) Pause Young (Normal) (G1 Evacuation Pause) 61M->12M(512M) 10.880ms
[11.801s][info][gc] GC(16) Pause Young (Normal) (G1 Evacuation Pause) 62M->12M(512M) 10.775ms
[12.700s][info][gc] GC(17) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.004ms
[13.004s][info][gc] GC(18) Pause Young (Concurrent Start) (G1 Humongous Allocation) 320M->56M(512M) 158.334ms
[13.006s][info][gc,marking] GC(18) Concurrent Mark Cycle
[13.221s][info][gc] GC(19) Pause Young (Normal) (G1 Evacuation Pause) 58M->11M(512M) 10.991ms
[14.001s][info][gc] GC(20) Pause Young (Normal) (G1 Evacuation Pause) 59M->11M(512M) 10.880ms
[14.556s][info][gc] GC(21) Pause Young (Normal) (G1 Evacuation Pause) 192M->36M(512M) 44.231ms
[15.001s][info][gc] GC(22) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.001ms
[15.901s][info][gc] GC(23) Pause Young (Normal) (G1 Evacuation Pause) 61M->12M(512M) 10.998ms
[16.001s][info][gc] GC(24) Pause Young (Concurrent Start) (G1 Humongous Allocation) 384M->64M(512M) 198.445ms
[16.003s][info][gc,marking] GC(24) Concurrent Mark Cycle
[16.201s][info][gc] GC(25) Pause Young (Normal) (G1 Evacuation Pause) 66M->13M(512M) 11.102ms
[17.001s][info][gc] GC(26) Pause Young (Normal) (G1 Evacuation Pause) 62M->12M(512M) 10.991ms
[17.902s][info][gc] GC(27) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.004ms
[18.001s][info][gc] GC(28) Pause Young (Normal) (G1 Evacuation Pause) 62M->12M(512M) 10.880ms
[18.890s][info][gc] GC(29) Pause Young (Normal) (G1 Evacuation Pause) 61M->12M(512M) 10.993ms
[19.001s][info][gc] GC(30) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.102ms
[19.890s][info][gc] GC(31) Pause Young (Normal) (G1 Evacuation Pause) 64M->13M(512M) 11.223ms
[20.001s][info][gc] GC(32) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 10.991ms
[20.112s][info][gc] GC(33) Pause Young (Normal) (G1 Evacuation Pause) 48M->14M(512M) 10.880ms
[20.115s][info][gc] GC(34) Pause Young (Normal) (G1 Evacuation Pause) 48M->14M(512M) 10.880ms
[21.003s][info][gc] GC(35) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 10.775ms
[21.780s][info][gc] GC(36) Pause Young (Normal) (G1 Evacuation Pause) 62M->12M(512M) 11.102ms
[22.003s][info][gc] GC(37) Pause Young (Normal) (G1 Evacuation Pause) 48M->14M(512M) 10.775ms
[22.891s][info][gc] GC(38) Pause Full (G1 Compaction Pause) 480M->120M(512M) 2104.332ms
# Note: 38 GC events in 22 seconds = 1.7 pauses/second (healthy G1 targets < 0.5/second)
# Note: 480MB -> 120MB in Full GC confirms heap was nearly exhausted before compaction
# ALLOCATION_RATE_HIGH: 480MB promoted to old-gen in 22 seconds indicates excessive allocation churn
[23.901s][info][gc] GC(39) Pause Young (Normal) (G1 Evacuation Pause) 48M->12M(512M) 11.002ms
[24.801s][info][gc] GC(40) Pause Young (Normal) (G1 Evacuation Pause) 60M->12M(512M) 11.004ms
[25.002s][info][gc] GC(41) Pause Young (Concurrent Start) (G1 Humongous Allocation) 256M->52M(512M) 161.223ms
[25.004s][info][gc,marking] GC(41) Concurrent Mark Cycle
[25.891s][info][gc] GC(42) Pause Young (Normal) (G1 Evacuation Pause) 54M->11M(512M) 10.991ms
GCEOF

# ── heap-histogram.txt ─────────────────────────────────────────────────────────
cat > "$WORK/heap-histogram.txt" << 'HISTEOF'
 num     #instances         #bytes  class name (module)
------  -----------  -----------  ----------
   1:       8421234      674698720  [B
   2:       6234891      149637384  java.lang.String
   3:            12      132120576  com.example.EventProcessor$ProcessingBuffer
   4:       4891234       78259744  java.util.HashMap$Node
   5:       2341092       56186208  char[]
   6:       1823401       43761624  java.util.concurrent.ConcurrentHashMap$Node
   7:        934521       22428504  java.lang.Object[]
   8:        821304       19711296  java.util.ArrayList
   9:        312091        9986912  java.util.LinkedList$Node
  10:        234501        7504032  java.lang.StringBuilder
  11:         98231        3141792  java.lang.Integer
  12:         12441        2985840  java.util.TreeMap$Entry
  13:         34021        1361640  com.example.EventProcessor$EventMetadata
  14:          8912         713600  com.example.routing.RouteEntry
  15:          4421         354240  java.lang.Class
Total      26432913     1200714360
# STRING_CHURN: 6.2M String instances indicate hot-loop string allocation in event processing pipeline
# HUMONGOUS_ALLOC: ProcessingBuffer has 12 instances x ~11MB = 132MB; each exceeds G1 region size (4M)
# [B byte arrays at top confirm large byte buffer allocations bypassing young generation
HISTEOF

# ── check-answers.sh ───────────────────────────────────────────────────────────
cat > "$WORK/check-answers.sh" << 'CHECKEOF'
#!/usr/bin/env bash
set -uo pipefail

WORK_DIR="$(cd "$(dirname "$0")" && pwd)"

if [ $# -ne 3 ]; then
  echo "Usage: ./check-answers.sh <cause1> <cause2> <cause3>"
  echo "Expected keywords (any order, case-insensitive):"
  echo "  humongous"
  echo "  string_churn"
  echo "  high_allocation_rate"
  exit 1
fi

a1="$(echo "$1" | tr '[:upper:]' '[:lower:]')"
a2="$(echo "$2" | tr '[:upper:]' '[:lower:]')"
a3="$(echo "$3" | tr '[:upper:]' '[:lower:]')"
all_answers="$a1 $a2 $a3"

check_keyword() {
  local keyword="$1"
  local alt="${2:-}"
  if echo "$all_answers" | grep -qw "$keyword"; then
    return 0
  fi
  if [ -n "$alt" ] && echo "$all_answers" | grep -qw "$alt"; then
    return 0
  fi
  return 1
}

errors=0

if ! check_keyword "humongous"; then
  echo "WRONG: cause 1 — look for lines containing 'Humongous Allocation' in gc.log"
  errors=$((errors + 1))
fi

if ! check_keyword "string_churn" "string"; then
  echo "WRONG: cause 2 — check java.lang.String count in heap-histogram.txt"
  errors=$((errors + 1))
fi

if ! check_keyword "high_allocation_rate" "allocation_rate" "allocation_churn"; then
  echo "WRONG: cause 3 — count how many 'Pause Young' events appear per second in gc.log"
  errors=$((errors + 1))
fi

if [ "$errors" -eq 0 ]; then
  echo
  echo "All three root causes identified. Here is your flag:"
  echo
  cat "$WORK_DIR/.flag"
  echo
else
  echo
  echo "$errors cause(s) incorrect. Re-read the evidence files and try again."
fi
CHECKEOF

chmod +x "$WORK/check-answers.sh"

# ── .flag ──────────────────────────────────────────────────────────────────────
printf '%s' 'KUBE{humongous_object_kills_g1_throughput}' > "$WORK/.flag"

echo
echo "Work directory : $WORK"
echo
echo "Evidence files planted:"
echo "  gc.log             — G1GC unified log from a 60-second incident window"
echo "  heap-histogram.txt — jcmd GC.class_histogram output from same window"
echo
echo "Analyze the files, then:"
echo "  cd $WORK"
echo "  ./check-answers.sh <cause1> <cause2> <cause3>"
echo
echo "Expected keywords (any order): humongous  string_churn  high_allocation_rate"
