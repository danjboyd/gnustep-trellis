#!/bin/bash
# TrellisPreview's export and appearance, headless: --snapshot with
# --export-json writes the frames JSON (the trellis-render --json
# document, lint included), and --appearance light|dark picks the
# Adwaita colour scheme (window background light vs dark), checked in the
# JSON and in the PNG's pixels (scripts/png-check.py). Prints
# PREVIEWEXPORT OK.
set -u
cd "$(dirname "$0")/../.."
APP="${PREVIEW:-scripts/run-headless.sh TrellisPreview.app/TrellisPreview}"
out=$(mktemp -d)
fail=0
# Each invocation's whole output is kept with the per-test logs, and any
# nonzero exit is reported even when its files were written (the exit
# status is decided as before).
rm -f obj/gui-tests/previewexport-*.log
keep() {  # name rc: keep the log; report a nonzero rc with its last 3 lines
  cp "$out/$1.log" "obj/gui-tests/previewexport-$1.log" 2>/dev/null
  if [ "$2" -ne 0 ]; then
    echo "PREVIEWEXPORT: $1 rc=$2 (full output: obj/gui-tests/previewexport-$1.log)"
    grep -v _NET_WORKAREA "$out/$1.log" | tail -3 | sed 's/^/PREVIEWEXPORT:     /'
  fi
}
# The dark scheme needs Adwaita; without it, the dark check is skipped,
# saying so (TRELLIS_REQUIRE_ADWAITA=1 fails instead).
bash Tests/Scripts/have-theme.sh; have=$?
skipped=""
appearances="light dark"
if [ $have -eq 1 ]; then appearances=light; skipped=" (dark skipped: Adwaita theme not installed)"
elif [ $have -ne 0 ]; then fail=1; fi
for ap in $appearances; do
  $APP Examples/TrellisDemo/Settings.trellis --snapshot "$out/$ap.png" --export-json "$out/$ap.json" \
    --appearance "$ap" --width 520 --height 400 -GSTheme Adwaita >"$out/$ap.log" 2>&1
  arc=$?; keep "$ap" $arc
  if [ ! -s "$out/$ap.png" ] || [ ! -s "$out/$ap.json" ]; then
    echo "FAIL $ap: no PNG or JSON (rc=$arc; $(grep -v _NET_WORKAREA "$out/$ap.log" | tail -1))"; fail=1
    continue
  fi
  python3 -I - "$out/$ap.json" "$ap" <<'PY' || fail=1
import json, sys
d = json.load(open(sys.argv[1])); ap = sys.argv[2]
for k in ("trellis", "source", "viewport", "root", "lint", "appearance", "focusOrder"):
    assert k in d, f"missing key {k}"
bg = d["root"]["windowBackground"].lstrip("#")
lum = sum(int(bg[i:i + 2], 16) for i in (0, 2, 4)) / (3 * 255)
ok = (lum > 0.6) if ap == "light" else (lum < 0.4)
fo = d["focusOrder"]
ok = ok and isinstance(fo, list) and len(fo) >= 1   # macOS: 1 with full keyboard access off
print(f"{'ok  ' if ok else 'FAIL'} {ap}: window background #{bg}, {len(d['lint'])} lint finding(s), {len(fo)} in Tab order")
sys.exit(0 if ok and d["appearance"] == ap and d["viewport"]["width"] == 520 else 1)
PY
  # The image itself, not just the JSON: 520x400 pixels (snapshots are 1x),
  # a background that matches the appearance, and something drawn.
  python3 -I scripts/png-check.py "$out/$ap.png" --size 520x400 --appearance "$ap" || fail=1
done
# The Focus Order overlay draws over the plain snapshot.
$APP Examples/TrellisDemo/Settings.trellis --snapshot "$out/plain.png" --width 520 --height 400 >"$out/p.log" 2>&1; prc=$?; keep p $prc
$APP Examples/TrellisDemo/Settings.trellis --snapshot "$out/focus.png" --focus-order --width 520 --height 400 >"$out/f.log" 2>&1; frc=$?; keep f $frc
if [ -s "$out/plain.png" ] && [ -s "$out/focus.png" ] && ! cmp -s "$out/plain.png" "$out/focus.png"; then
  echo "ok   focus-order overlay drawn"
else
  echo "FAIL focus-order overlay: snapshot missing or unchanged (plain rc=$prc, focus rc=$frc; logs obj/gui-tests/previewexport-p.log, -f.log)"; fail=1
  for l in p f; do [ -s "$out/$l.png" ] || grep -v _NET_WORKAREA "$out/$l.log" | tail -3 | sed "s/^/PREVIEWEXPORT:     $l: /"; done
fi
rm -rf "${out:?}"
[ $fail -eq 0 ] && echo "PREVIEWEXPORT OK$skipped" || { echo "PREVIEWEXPORT FAIL"; exit 1; }
