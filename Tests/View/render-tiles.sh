#!/bin/bash
# trellis-render's tiled capture (a render bigger than the screen allows a
# window: Windows runners): forced into 500x300 tiles, the PNG is the same
# bytes as the whole render. RENDER=path/to/trellis-render; run under
# scripts/run-headless.sh's environment (check-gui does). Prints
# RENDERTILES OK.
set -u
R=${RENDER:-obj/trellis-render}
D=$(mktemp -d "${TMPDIR:-/tmp}/rtiles.XXXXXX")
trap 'rm -rf "$D"' EXIT
F=Tests/Packs/gallery/sidebar-list-detail.trellis
scripts/run-headless.sh "$R" "$F" --width 1280 --height 720 --png "$D/whole.png" > /dev/null 2>&1 || { echo "RENDERTILES FAIL: whole render"; exit 1; }
TRELLIS_RENDER_TILE_W=500 TRELLIS_RENDER_STRIP=300 scripts/run-headless.sh "$R" "$F" --width 1280 --height 720 --png "$D/tiled.png" > /dev/null 2>&1 \
  || { echo "RENDERTILES FAIL: tiled render"; exit 1; }
if cmp -s "$D/whole.png" "$D/tiled.png"; then echo "RENDERTILES OK"; else echo "RENDERTILES FAIL: tiled PNG differs from the whole render"; exit 1; fi
