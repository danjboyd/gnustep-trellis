#!/bin/bash
# scripts/pack-check.sh lints the pack file before any render. Run from a
# shell without the toolchain's environment (no env.sh sourced: a plain
# login shell), trellis-lint couldn't find gnustep-base, and the loader's
# "error while loading shared libraries" read as a lint error, so a clean
# pack failed with "the pack doesn't lint clean" (Adwaita's pack, from
# gnustep-cssbox's own sweep). Here, with a clean environment and no
# renders (--views of a name that isn't in the gallery): a clean pack is
# clean; a pack with a lint error still fails (1) and says so.
# Prints PACKLINTENV OK.
cd "$(dirname "$0")/../.."
[ "$(uname)" = Darwin ] && { echo "PACKLINTENV OK (skipped: macOS needs no toolchain environment)"; exit 0; }
[ -x obj/trellis-lint ] || { echo "PACKLINTENV FAIL: no obj/trellis-lint (make first)"; exit 1; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/packlint.XXXXXX"); trap 'rm -rf "$tmp"' EXIT

# A clean environment, as in env-sh-vars.sh: the toolchain the caller
# uses, but nothing of it set up.
tcenv=() base=/usr/bin:/bin
acct=$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f6)
if [ -n "${TRELLIS_TOOLCHAIN:-}" ]; then
  tcenv=(TRELLIS_TOOLCHAIN="$TRELLIS_TOOLCHAIN")
elif [ -n "${TRELLIS_TOOLCHAIN+set}" ] || [ ! -d "${acct:-$HOME}/opt/trellis-toolchain" ]; then
  gc=$(command -v gnustep-config) || { echo "PACKLINTENV FAIL: no Trellis toolchain and no gnustep-config on PATH"; exit 1; }
  base="$(dirname "$gc"):$base"
  [ -n "${TRELLIS_TOOLCHAIN+set}" ] && tcenv=(TRELLIS_TOOLCHAIN=)
fi
run() {   # PACK -> the log; the exit code in $tmp/rc
  env -i HOME="$HOME" PATH="$base" "${tcenv[@]}" PACK_CHECK_HOME="$tmp/home" \
    scripts/pack-check.sh --theme GNUstep --pack "$1" --views no-such-view --out "$tmp/out" > "$tmp/log" 2>&1
  echo $? > "$tmp/rc"
}
fail=0
run Resources/Packs/NeXT/roles.trellis
if grep -q "doesn't lint clean\|didn't run" "$tmp/log" || grep -q "error while loading" "$tmp/out/log/pack-lint.log" 2>/dev/null; then
  echo "FAIL a clean pack, from a shell without the toolchain's environment, lints clean:"; head -5 "$tmp/log"; fail=1
fi
sed 's|--tr-window: #aaaaaa;|--tr-window: #aaaaaa; window-colour: #ff0000;|' Resources/Packs/NeXT/roles.trellis > "$tmp/bad.trellis"
run "$tmp/bad.trellis"
if [ "$(cat "$tmp/rc")" != 1 ] || ! grep -q "doesn't lint clean" "$tmp/log"; then
  echo "FAIL a pack with a lint error fails with 1 (got $(cat "$tmp/rc")):"; head -5 "$tmp/log"; fail=1
fi
[ $fail = 0 ] && echo "PACKLINTENV OK" || echo "PACKLINTENV FAIL"
exit $fail
