#!/bin/bash
# Runs started at the same moment must each get a display of their own from
# scripts/run-headless.sh: several at once, a few rounds. Then again with
# each run in a network namespace of its own, sharing only /tmp, as in a
# sandbox (left out, and said, where that isn't allowed).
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
[ $bad -eq 0 ] && echo "check-run-headless: OK" || { echo "check-run-headless: FAIL: runs shared a display"; exit 1; }
