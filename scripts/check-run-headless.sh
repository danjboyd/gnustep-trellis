#!/bin/bash
# Runs started at the same moment must each get a display of their own from
# scripts/run-headless.sh: several at once, a few rounds. With NO_DISPLAYFD=1
# an Xvfb without -displayfd is put first on PATH, for the script's fallback.
#
#   scripts/check-run-headless.sh [runs at once] [rounds]
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
RUNS=${1:-6} ROUNDS=${2:-5}
T=$(mktemp -d /tmp/rhc.XXXXXX)
trap 'rm -rf "$T"' EXIT
if [ -n "${NO_DISPLAYFD:-}" ]; then
  mkdir "$T/bin"
  printf '#!/bin/bash\n[ "$1" != -displayfd ] || { echo "Unrecognized option: -displayfd" >&2; exit 1; }\nexec %q "$@"\n' "$(command -v Xvfb)" > "$T/bin/Xvfb"
  chmod +x "$T/bin/Xvfb"; export PATH="$T/bin:$PATH"
fi
bad=0
for round in $(seq 1 "$ROUNDS"); do
  rm -f "$T"/out.*
  pids=()
  for r in $(seq 1 "$RUNS"); do
    mkdir -p "$T/h$r"
    # Each holds its display for 2 s, so the runs overlap.
    TRELLIS_GNUSTEP_HOME="$T/h$r" "$HERE/run-headless.sh" bash -c 'echo "$DISPLAY"; sleep 2' > "$T/out.$r" 2>"$T/err.$r" &
    pids+=($!)
  done
  for r in $(seq 1 "$RUNS"); do
    wait "${pids[$((r - 1))]}" || { echo "check-run-headless: FAIL: run $r of round $round didn't start:"; head -5 "$T/err.$r"; wait; exit 1; }
  done
  got=$(cat "$T"/out.* | sort -u | grep -c '^:[0-9]') || got=0
  echo "round $round: $got displays for $RUNS runs ($(cat "$T"/out.* | tr '\n' ' '))"
  [ "$got" -eq "$RUNS" ] || bad=1
done
[ $bad -eq 0 ] && echo "check-run-headless: OK" || { echo "check-run-headless: FAIL: runs shared a display"; exit 1; }
