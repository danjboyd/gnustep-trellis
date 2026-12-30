# Source this: . scripts/env.sh   (Trellis dev environment, private GNUSTEP_HOME)
# It sets no plain shell variables of its own (callers' P, S, etc. are left
# alone). The toolchain is TRELLIS_TOOLCHAIN, by default opt/trellis-toolchain
# in the account's home from the password database, not $HOME: callers run
# GUI tools with a private HOME (skills/trellis-mockup), and render.sh
# sources this again under it. It is exported, so a nested source finds it.
# Without TRELLIS_TOOLCHAIN and without that folder, a GNUstep already set
# up in the shell (gnustep-config on PATH) is used unchanged. Set but empty
# (TRELLIS_TOOLCHAIN= scripts/pack-check.sh ...): always the shell's own
# GNUstep, even when that folder exists (adwaita runs the system one).
if [ -n "${TRELLIS_TOOLCHAIN+set}" ] && [ -z "$TRELLIS_TOOLCHAIN" ]; then
  command -v gnustep-config >/dev/null 2>&1 \
    || echo "env.sh: warning: TRELLIS_TOOLCHAIN is empty (use this shell's GNUstep), but no gnustep-config is on PATH" >&2
elif [ -z "${TRELLIS_TOOLCHAIN:-}" ]; then
  _trellis_tc="$(getent passwd "$(id -un)" 2>/dev/null | cut -d: -f6)"
  _trellis_tc="${_trellis_tc:-$HOME}/opt/trellis-toolchain"
  # No Trellis toolchain there, but a GNUstep already set up in this shell
  # (MSYS2 CLANG64 with a gnustep-cli root, a distribution's GNUstep): use
  # that one as it is.
  if [ ! -d "$_trellis_tc" ] && command -v gnustep-config >/dev/null 2>&1; then
    _trellis_tc=""
  else
    TRELLIS_TOOLCHAIN=$_trellis_tc
  fi
fi
if [ -n "${TRELLIS_TOOLCHAIN:-}" ]; then
  export TRELLIS_TOOLCHAIN
  _trellis_tc=$TRELLIS_TOOLCHAIN
  export PATH="$_trellis_tc/bin:$PATH" LD_LIBRARY_PATH="$_trellis_tc/lib:${LD_LIBRARY_PATH:-}"
  export CPATH="$_trellis_tc/include" LIBRARY_PATH="$_trellis_tc/lib"
  # A shell set up for another GNUstep (the system's /usr/GNUstep: its
  # GNUSTEP_MAKEFILES, a stale GNUSTEP_CONFIG_FILE) made GNUstep.sh keep
  # those paths, and apps ran on the system gnustep-gui/back instead of the
  # toolchain's (cardtable: NSTimers in common modes never fired). Clear
  # them first; GNUSTEP_HOME is the caller's.
  for _trellis_v in $(env | sed -n 's/^\(GNUSTEP_[A-Z_]*\)=.*/\1/p'); do
    [ "$_trellis_v" = GNUSTEP_HOME ] || unset "$_trellis_v"
  done
  unset _trellis_v
  set +u; . "$_trellis_tc/GNUstep/System/Library/Makefiles/GNUstep.sh"
  # The toolchain's GNUstep may be a link to a root elsewhere, whose
  # GNUstep.sh reports its own path: compare where both really are, too.
  case "${GNUSTEP_MAKEFILES:-}" in
    "$_trellis_tc"/*) ;;
    *) (_g=$(cd "$_trellis_tc/GNUstep" 2>/dev/null && pwd -P) && [ -n "${GNUSTEP_MAKEFILES:-}" ] \
          && _m=$(cd "$GNUSTEP_MAKEFILES" 2>/dev/null && pwd -P) && case "$_m/" in "$_g"/*) ;; *) false;; esac) \
        || echo "env.sh: warning: GNUSTEP_MAKEFILES is ${GNUSTEP_MAKEFILES:-unset}, not under $_trellis_tc" >&2;;
  esac
fi
unset _trellis_tc
# GUI runs (tests, trellis-render) must never touch the real ~/GNUstep defaults:
# scripts/run-headless.sh runs them with HOME set to this throwaway directory.
export TRELLIS_GNUSTEP_HOME="${TRELLIS_GNUSTEP_HOME:-$HOME/.cache/trellis-gnustep-home}"
