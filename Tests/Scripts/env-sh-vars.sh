#!/bin/bash
# scripts/env.sh must leave the caller's shell variables alone: it is
# sourced into agents' own shells (docs, skills/trellis-mockup), and a
# clobbered variable once sent an install prefix and a private
# GNUSTEP_HOME into the toolchain directory. Prints ENVSH OK.
cd "$(dirname "$0")/../.."

# The toolchain the checks below should find is the one this run uses: the
# caller's TRELLIS_TOOLCHAIN, else opt/trellis-toolchain in the account's
# home, else a GNUstep already on PATH (a gnustep-cli root, a
# distribution's), which env.sh then uses as it is. Only that GNUstep's bin
# directory is kept on the clean PATH.
tcenv=()
base=/usr/bin:/bin
acct=$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f6)
if [ -n "${TRELLIS_TOOLCHAIN:-}" ]; then
  tcenv=(TRELLIS_TOOLCHAIN="$TRELLIS_TOOLCHAIN")
elif [ -n "${TRELLIS_TOOLCHAIN+set}" ] || [ ! -d "${acct:-$HOME}/opt/trellis-toolchain" ]; then
  gc=$(command -v gnustep-config) || { echo "ENVSH FAIL: no Trellis toolchain and no gnustep-config on PATH"; exit 1; }
  base="$(dirname "$gc"):$base"
  [ -n "${TRELLIS_TOOLCHAIN+set}" ] && tcenv=(TRELLIS_TOOLCHAIN=)
fi

out=$(env -i HOME="$HOME" PATH="$base" "${tcenv[@]}" bash -c '
  P=caller-P S=caller-S TC=caller-TC prefix=caller-prefix
  . scripts/env.sh >/dev/null 2>&1
  echo "$P|$S|$TC|$prefix|${_trellis_tc-unset}|$(command -v gnustep-config >/dev/null && echo tool)"')
want="caller-P|caller-S|caller-TC|caller-prefix|unset|tool"
[ "$out" = "$want" ] || { echo "ENVSH FAIL: got '$out', wanted '$want'"; exit 1; }

# A private HOME (as the mockup skill asks for) must not move the
# toolchain: the default comes from the account's home, and a nested
# source after HOME changes still finds it.
priv=$(TMPDIR=/tmp mktemp -d /tmp/envh.XXXXXX)
trap 'rm -rf -- "${priv:?}"' EXIT
out=$(env -i HOME="$priv" PATH="$base" "${tcenv[@]}" bash -c '
  . scripts/env.sh >/dev/null 2>&1; command -v gnustep-config >/dev/null && echo tool')
[ "$out" = tool ] || { echo "ENVSH FAIL: with a private HOME the toolchain was not found"; exit 1; }
out=$(env -i HOME="$HOME" PATH="$base" "${tcenv[@]}" bash -c '
  . scripts/env.sh >/dev/null 2>&1; export HOME="$1"
  bash -c ". scripts/env.sh >/dev/null 2>&1 && command -v gnustep-config >/dev/null && echo tool"' _ "$priv")
[ "$out" = tool ] || { echo "ENVSH FAIL: a nested source under a changed HOME lost the toolchain"; exit 1; }

# The warning about a GNUstep outside the toolchain. Stand-in toolchains,
# so no GNUstep is needed: "link" reaches its root through a symbolic link
# and the root's GNUstep.sh reports its own path (no warning); "wrong" ends
# up with another GNUstep's makefiles (a warning), "none" with none.
mk=System/Library/Makefiles
mkdir -p "$priv/root/$mk" "$priv/other/$mk" "$priv/link" "$priv/wrong/GNUstep/$mk" "$priv/none/GNUstep/$mk"
ln -s "$priv/root" "$priv/link/GNUstep"
echo "export GNUSTEP_MAKEFILES='$priv/root/$mk'" > "$priv/root/$mk/GNUstep.sh"
echo "export GNUSTEP_MAKEFILES='$priv/other/$mk'" > "$priv/wrong/GNUstep/$mk/GNUstep.sh"
: > "$priv/none/GNUstep/$mk/GNUstep.sh"
for t in link:0 wrong:1 none:1; do
  n=$(env -i HOME="$HOME" PATH=/usr/bin:/bin TRELLIS_TOOLCHAIN="$priv/${t%:*}" bash -c '. scripts/env.sh' 2>&1 >/dev/null \
      | grep -c 'warning: GNUSTEP_MAKEFILES')
  [ "$n" = "${t#*:}" ] || { echo "ENVSH FAIL: toolchain '${t%:*}': $n warning(s), wanted ${t#*:}"; exit 1; }
done
echo "ENVSH OK"
