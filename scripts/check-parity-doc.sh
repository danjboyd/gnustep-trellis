#!/bin/bash
# Each example in docs/swiftui-parity.md (in a table, in backquotes, from a
# "<") must lint without errors, inside a <column> unless it is a root itself. --out DIR also leaves them there as files.
cd "$(dirname "$0")/.."
LINT="${LINT:-./obj/trellis-lint}"
if [ "$1" = --out ]; then d=$2; mkdir -p "$d"; else d=$(mktemp -d); trap 'rm -rf "$d"' EXIT; fi
awk -F'`' '/^\|/ { for (i = 2; i <= NF; i += 2) if ($i ~ /^<.*>$/ && $i ~ /(\/>|<\/[a-z-]*>)$/)
    { f = sprintf("%s/line-%03d-%d.trellis", d, NR, i / 2); print ($i ~ /^<column size-window=/ ? $i : "<column>" $i "</column>") > f; close(f) } }' d="$d" docs/swiftui-parity.md
n=0; bad=0
for f in "$d"/line-*.trellis; do
  n=$((n+1))
  out=$($LINT "$f" 2>&1) || { bad=$((bad+1)); echo "FAIL docs/swiftui-parity.md $(basename "$f" .trellis): $out"; }
done
echo "swiftui-parity examples: $((n-bad))/$n"
[ $bad -eq 0 ] && [ $n -gt 50 ]
