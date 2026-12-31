#!/bin/bash
# Runs started at the same moment must each get a display of their own from
# scripts/run-headless.sh: several at once, a few rounds. Then again with
# each run in a network namespace of its own, sharing only /tmp, as in a
# sandbox (left out, and said, where that isn't allowed).
#
# And a check killed at its time limit must say so: a check that sleeps
# ends its log with "FAIL name: timed out after n s", and every check of
# make check-gui shows such a line.
#
#   scripts/check-run-headless.sh [runs at once] [rounds]
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
RUNS=${1:-6} ROUNDS=${2:-5}
T=$(mktemp -d /tmp/rhc.XXXXXX)
trap 'rm -rf "$T"' EXIT
bad=0
spaces=("")
if unshare -cn true 2>/dev/null; then spaces+=("unshare -cn"); else echo "network namespaces: not allowed here, left out"; fi
for ns in "${spaces[@]}"; do
for round in $(seq 1 "$ROUNDS"); do
  rm -f "$T"/out.*
  pids=()
  for r in $(seq 1 "$RUNS"); do
    mkdir -p "$T/h$r"
    # Each holds its display for 2 s, so the runs overlap.
    TRELLIS_GNUSTEP_HOME="$T/h$r" $ns "$HERE/run-headless.sh" bash -c 'echo "$DISPLAY"; sleep 2' > "$T/out.$r" 2>"$T/err.$r" &
    pids+=($!)
  done
  for r in $(seq 1 "$RUNS"); do
    wait "${pids[$((r - 1))]}" || { echo "check-run-headless: FAIL: run $r of round $round didn't start:"; head -5 "$T/err.$r"; wait; exit 1; }
  done
  # Nothing of the script's own search for a display.
  if grep -h "run-headless" "$T"/err.*; then echo "check-run-headless: FAIL: the script printed that"; exit 1; fi
  got=$(cat "$T"/out.* | sort -u | grep -c '^:[0-9]') || got=0
  echo "round $round${ns:+, own network namespaces}: $got displays for $RUNS runs ($(cat "$T"/out.* | tr '\n' ' '))"
  [ "$got" -eq "$RUNS" ] || bad=1
done
done
# A check that never ends, and one that does in time.
printf '#!/bin/sh\necho started\nsleep 30\n' > "$T/sleepy"; chmod +x "$T/sleepy"
rc=0; A=1 timeout 4 "$HERE/run-headless.sh" env B=1 "$T/sleepy" x > "$T/log" 2>&1 || rc=$?
echo "a check that sleeps: exit $rc, \"$(tail -1 "$T/log")\""
[ $rc -eq 124 ] && grep -qx started "$T/log" && tail -1 "$T/log" | grep -qE '^FAIL sleepy: timed out after [0-9]+ s$' \
  || { echo "check-run-headless: FAIL: a check killed at its time limit doesn't say so"; exit 1; }
rc=0; timeout 20 "$HERE/run-headless.sh" sh -c 'echo quick; exit 7' > "$T/log" 2>&1 || rc=$?
[ $rc -eq 7 ] && [ "$(cat "$T/log")" = quick ] \
  || { echo "check-run-headless: FAIL: a check that ends in time: exit $rc, $(cat "$T/log")"; exit 1; }
# The line is only in the log: what check-gui prints of it must include it.
python3 -I - "$HERE/../GNUmakefile" <<'PY' || { echo "check-run-headless: FAIL: these would time out in silence"; exit 1; }
import re, sys
body = open(sys.argv[1]).read().split('\ncheck-gui:', 1)[1]
logs = set(re.findall(r'run-headless\.sh [^>\n]*?> (\S+\.log)', body))
steps = re.split(r';|\\\n|&&|\bthen\b', body)
hidden = [l for l in sorted(logs) if not any(l in s and re.search(r'\^FAIL|[|"]FAIL|tail -\d|cat ', s) and 'grep -q' not in s for s in steps)]
print('%d logs of make check-gui, %d that hide a FAIL line %s' % (len(logs), len(hidden), ' '.join(hidden)))
sys.exit(1 if hidden or len(logs) < 100 else 0)
PY
[ $bad -eq 0 ] && echo "check-run-headless: OK" || { echo "check-run-headless: FAIL: runs shared a display"; exit 1; }
