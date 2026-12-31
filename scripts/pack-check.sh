#!/bin/bash
# pack-check: render the pack gallery under a theme and gate on the result.
#
#   scripts/pack-check.sh --theme Adwaita [--theme-bundle path/Adwaita.theme]
#       [--pack path/roles.trellis]   (registered for the theme, as an app would)
#       [--appearances "light dark"] [--widths "480 900"] [--views "chat stress"]
#       [--env-hook path/hook.sh] [--trellis BUILD_DIR] [--out DIR]
#
# Every view in Tests/Packs/gallery/views.txt is rendered with
# trellis-render, headless and isolated (scripts/run-headless.sh, with a
# private GNUSTEP_HOME under --out), once per appearance and width. Out:
# The private home is ~/.cache/trellis-pack-check/THEME (PACK_CHECK_HOME
# overrides; GNUstep's sockets need a short path).
#   DIR/png/VIEW-APPEARANCE-W.png, DIR/json/... (frames, lint, rolePacks)
#   DIR/summary.json  one entry per view x appearance x width
#   DIR/index.html    the contact sheet (same tile order in every theme)
# Exit: 0 clean; 1 a lint error (in a render, or in the pack file itself); 3 the theme's role pack didn't load; 2 usage, trellis-lint not running,
# or a render that crashed. Roles that fell through to the fallback pack are
# listed, not failed: falling through is allowed, but it should be a choice.
#
# --env-hook: a script sourced before each render with the appearance as $1
# (and $PACK_CHECK_OUT): a theme sets its own settings there (Adwaita: a
# GSettings keyfile for color-scheme and accent; see docs/pack-testing.md).
# Without it, the appearance goes to trellis-render --appearance.
#
# PACK_CHECK_TIMEOUT=60 stops any one render after 60 seconds.
#
# macOS: scripts/pack-check.sh --theme Cocoa renders in the logged-in
# session with AppKit (no Xvfb, no GNUstep home; --theme-bundle is unused).
set -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/.." && pwd)

theme="" bundle="" pack="" appearances="light dark" widths="" views="" hook="" build="$ROOT/obj" out=""
while [ $# -gt 0 ]; do
  case "$1" in
    --theme) theme=$2; shift 2;;
    --theme-bundle) bundle=$2; shift 2;;
    --pack) pack=$(cd "$(dirname "$2")" && pwd)/$(basename "$2"); shift 2;;
    --appearances) appearances=$2; shift 2;;
    --widths) widths=$2; shift 2;;
    --views) views=$2; shift 2;;
    --env-hook) hook=$2; shift 2;;
    --trellis) build=$(cd "$2" && pwd); shift 2;;
    --out) out=$2; shift 2;;
    -h|--help) sed -n 2,25p "$0"; exit 0;;
    *) echo "pack-check: unknown option $1" >&2; exit 2;;
  esac
done
[ -n "$theme" ] || { echo "pack-check: --theme NAME is required (GNUstep for the plain theme)" >&2; exit 2; }
[ -x "$build/trellis-render" ] || { echo "pack-check: no trellis-render in $build (make first, or pass --trellis)" >&2; exit 2; }
out=${out:-$ROOT/obj/pack-check/$theme}
mkdir -p "$out/png" "$out/json" "$out/log"
out=$(cd "$out" && pwd)

# A private home of our own, so a theme bundle can be installed into it.
# Short: GNUstep's socket paths under it must stay within 64 bytes.
home="${PACK_CHECK_HOME:-$HOME/.cache/trellis-pack-check/$theme}"
mkdir -p "$home/GNUstep/Library/Themes"
if [ -n "$bundle" ]; then
  [ -d "$bundle" ] || { echo "pack-check: no theme bundle at $bundle" >&2; exit 2; }
  rm -rf "$home/GNUstep/Library/Themes/$(basename "$bundle")"
  cp -R "$bundle" "$home/GNUstep/Library/Themes/"
fi
export TRELLIS_GNUSTEP_HOME="$home" PACK_CHECK_OUT="$out"
export LD_LIBRARY_PATH="$build${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"

# macOS: AppKit draws in the logged-in session, with no Xvfb and no
# GNUstep home to isolate; the appearance comes from --appearance, and
# the "theme" is Cocoa (Aqua). Elsewhere, run-headless.sh isolates.
cocoa=no
if [ "$(uname -s)" = Darwin ]; then
  cocoa=yes
  export DYLD_LIBRARY_PATH="$build${DYLD_LIBRARY_PATH:+:$DYLD_LIBRARY_PATH}"
fi
# PACK_CHECK_TIMEOUT=SECONDS: stop a render that runs longer (exit 142,
# counted as a crash). perl's alarm, since macOS has no timeout(1).
render() {
  if [ $cocoa != yes ]; then set -- "$HERE/run-headless.sh" "$@"; fi
  if [ -n "${PACK_CHECK_TIMEOUT:-}" ]; then
    perl -e 'alarm shift; exec @ARGV or die "exec: $!"' "$PACK_CHECK_TIMEOUT" "$@"
  else
    "$@"
  fi
}

status=0
runs="$out/runs.tsv"; : > "$runs"

# The pack itself goes through trellis-lint first: the loader drops what
# it can't use with only a log line (a <theme-tokens> name that isn't a
# --tr-* token), so a pack would still render. Its errors fail the check (1).
# It runs in the toolchain's environment, as the renders do (run-headless.sh
# sources env.sh): from a shell without it, the loader couldn't find
# gnustep-base, and its "error while loading shared libraries" read as a
# lint error. In the private home too. A lint that doesn't run is a usage failure (2), said as such.
packfile=$pack
[ -n "$packfile" ] || [ -z "$bundle" ] || packfile="$bundle/Resources/Trellis/roles.trellis"
if [ -n "$packfile" ] && [ -f "$packfile" ] && [ -x "$build/trellis-lint" ]; then
  ( [ $cocoa = yes ] || . "$HERE/env.sh" >/dev/null 2>&1
    export LD_LIBRARY_PATH="$build${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"
    if [ $cocoa = yes ]; then "$build/trellis-lint" "$packfile"
    else TRELLIS_NO_DISPLAY=1 "$HERE/run-headless.sh" env LD_LIBRARY_PATH="$LD_LIBRARY_PATH" "$build/trellis-lint" "$packfile"; fi ) > "$out/log/pack-lint.log" 2>&1
  lrc=$?
  if [ $lrc -eq 1 ] && grep -q ": error" "$out/log/pack-lint.log"; then
    status=1
    echo "pack-check: the pack doesn't lint clean ($out/log/pack-lint.log):"
    grep ": error" "$out/log/pack-lint.log" | head -10
  elif [ $lrc -ne 0 ]; then
    status=2
    echo "pack-check: trellis-lint didn't run on the pack (exit $lrc; $out/log/pack-lint.log):"
    head -3 "$out/log/pack-lint.log"
  fi
fi
while read -r name file height vwidths; do
  # A Windows checkout (autocrlf) ends each line with \r; the last field
  # keeps it (bash doesn't trim \r as whitespace).
  name=${name%$'\r'} file=${file%$'\r'} height=${height%$'\r'} vwidths=${vwidths%$'\r'}
  case "$name" in ''|'#'*) continue;; esac
  if [ -n "$views" ] && ! [[ " $views " == *" $name "* ]]; then continue; fi
  for a in $appearances; do
    for w in ${widths:-$vwidths}; do
      tag="$name-$a-$w"
      args=("$build/trellis-render" "$ROOT/$file" --width "$w" --height "$height"
            --png "$out/png/$tag.png" --json "$out/json/$tag.json" --lint)
      [ "$theme" = "GNUstep" ] || [ $cocoa = yes ] || args+=(--theme "$theme")
      [ -z "$pack" ] || args+=(--pack "$pack")
      if [ -n "$hook" ]; then
        ( . "$hook" "$a"; render "${args[@]}" ) > "$out/log/$tag.log" 2>&1
      else
        render "${args[@]}" --appearance "$a" > "$out/log/$tag.log" 2>&1
      fi
      rc=$?
      printf '%s\t%s\t%s\t%s\t%s\n' "$name" "$a" "$w" "$rc" "$file" >> "$runs"
      case $rc in
        0) ;;
        1) [ $status -eq 0 ] && status=1;;
        3) if grep -q '"packError"' "$out/json/$tag.json" 2>/dev/null; then status=3
           else [ $status -ne 3 ] && status=2; fi;;   # run-headless's own exit 3: isolation
        *) [ $status -ne 3 ] && status=2;;
      esac
      printf 'pack-check: %-40s exit %s\n' "$tag" "$rc"
    done
  done
done < "$ROOT/Tests/Packs/gallery/views.txt"

python3 -I "$HERE/pack-check-report.py" "$out" "$theme" || status=2
echo "pack-check: $out/index.html"
exit $status
