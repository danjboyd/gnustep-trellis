#!/bin/bash
# Renders Tests/View/scroll-container-query.trellis at 300px with the
# default theme (a classic scroller) and checks #probe is not hidden.
set -u
# RENDER: the trellis-render command (macOS: build/trellis-render).
RENDER=${RENDER:-scripts/run-headless.sh obj/trellis-render}
out=$(mktemp -d)
$RENDER Tests/View/scroll-container-query.trellis \
  --width 300 --height 200 --json "$out/q.json" >"$out/render.log" 2>&1
rrc=$?
# A render that didn't write the JSON (it refused, crashed or hung) is a
# failure with its reason, not a Python traceback with no verdict (base
# 1.31.1: trellis-render's isolation check refused, and the test printed
# neither OK nor FAIL).
if [ ! -s "$out/q.json" ]; then
  echo "SCROLLQUERY FAIL: trellis-render wrote no JSON (rc=$rrc)"
  grep -v _NET_WORKAREA "$out/render.log" | tail -3 | sed 's/^/     /'
  rm -rf "$out"; exit 1
fi
python3 -I - "$out/q.json" <<'PY'
import json, sys
d = json.load(open(sys.argv[1]))
def find(n):
    if n.get('id') == 'probe': return n
    for c in n.get('children', []):
        r = find(c)
        if r: return r
p = find(d['root'])
ok = p is not None and not p.get('hidden', False)
print('SCROLLQUERY OK' if ok else 'SCROLLQUERY FAIL: #probe hidden by a query that tested the scroller content')
sys.exit(0 if ok else 1)
PY
rc=$?; rm -rf "$out"; exit $rc
