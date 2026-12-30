#!/bin/bash
# Renders screens under light and dark appearances (Adwaita on GNUstep,
# Aqua/DarkAqua on macOS) and checks resolved text/background contrast:
# every real screen must have no low-contrast finding in either; the bad
# fixture must have one in dark. Run from the repo root, after make.
set -u
fail=0
# On GNUstep the checks need the Adwaita theme; without it every count
# is misleading, so they're skipped, saying so (TRELLIS_REQUIRE_ADWAITA=1
# fails instead; Tests/Scripts/have-theme.sh).
bash Tests/Scripts/have-theme.sh; have=$?
if [ $have -eq 1 ]; then
  echo "APPEARANCE OK (skipped: Adwaita theme not installed; looked in the private GNUSTEP_HOME and the LOCAL/SYSTEM/NETWORK Themes folders)"
  exit 0
elif [ $have -ne 0 ]; then
  echo "APPEARANCE FAIL: Adwaita theme not installed"; exit 1
fi
crashlog=$(mktemp "${TMPDIR:-/tmp}/appearance.XXXXXX"); trap 'rm -f "$crashlog"' EXIT
why() { grep -v _NET_WORKAREA "$crashlog" | tail -3 | sed 's/^/     /'; }
render() {  # file appearance -> prints the number of low-contrast findings, or CRASH
  local f=$1 ap=$2 sample="" out rc
  [ -f "${f%.trellis}.sample.json" ] && sample="--sample ${f%.trellis}.sample.json"
  out=$(${RENDER:-scripts/run-headless.sh obj/trellis-render} "$f" $sample --widths 340,900 --height 680 \
      --theme Adwaita --appearance "$ap" --lint 2>&1)
  rc=$?
  # A crash prints no findings, so check the exit status and the summary line.
  if [ $rc -ne 0 ] || ! grep -q "lint finding(s)" <<<"$out"; then
    printf '%s\n' "$out" > "$crashlog"   # its refusal or error, printed with the FAIL line
    echo "CRASH(rc=$rc)"; return
  fi
  grep -c "low-contrast" <<<"$out"
}
for f in Examples/TrellisDemo/*.trellis dogfood/AskDetail.trellis dogfood/tickets/Blocked.trellis dogfood/tickets/Batch.trellis dogfood/work/Work.trellis dogfood/work/Work-virtual.trellis dogfood/desk/*.trellis Tests/View/mark.trellis Tests/View/flat-chips.trellis; do
  for ap in light dark; do
    n=$(render "$f" $ap)
    if [ "${n#CRASH}" != "$n" ]; then echo "FAIL $f ($ap): trellis-render $n"; why; fail=1
    elif [ "$n" != 0 ]; then echo "FAIL $f ($ap): $n low-contrast finding(s)"; fail=1; fi
  done
done
n=$(render Tests/View/fixed-background.trellis dark)
if [ "$n" = 0 ] || [ "${n#CRASH}" != "$n" ]; then
  echo "FAIL fixed-background (dark): expected low-contrast, got $n"; [ "${n#CRASH}" != "$n" ] && why; fail=1
fi
[ $fail = 0 ] && echo "APPEARANCE OK"
exit $fail
