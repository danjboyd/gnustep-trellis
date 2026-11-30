#!/bin/bash
# Runs a GNUstep GUI command (trellis-render, GUI tests) isolated from the
# real user: a private Xvfb display and a throwaway GNUSTEP_HOME/HOME (on
# Windows/MSYS2, the private home only; see below). Fails closed if
# isolation cannot be set up.
#
#   scripts/run-headless.sh obj/trellis-render --screen ask --png ask.png
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
. "$HERE/env.sh"
set -u

PRIV=${TRELLIS_GNUSTEP_HOME:-$HOME/.cache/trellis-gnustep-home}
REAL_HOME=$HOME
mkdir -p "$PRIV"
case "$(cd "$PRIV" && pwd)" in
  "$REAL_HOME"|"$REAL_HOME/GNUstep"*) echo "run-headless: private home must not be the real home" >&2; exit 3;;
esac

# GNUstep.sh unsets GNUSTEP_HOME, so set it after sourcing; gnustep-base
# reads GNUSTEP_HOME (not HOME) for NSHomeDirectory.
export GNUSTEP_HOME="$PRIV" HOME="$PRIV"
unset GNUSTEP_USER_ROOT GNUSTEP_USER_DEFAULTS_DIR || true

# A short TMPDIR inside the private home. GNUstep puts its local
# message-port sockets (and gdnc's) under the temporary directory; a long
# caller TMPDIR pushed the socket path past the 108-byte limit and the app
# waited forever. The folder is fixed, not per run, so a gdnc left running
# by one run is reused by the next instead of piling up.
RH_TMP="$(cd "$PRIV" && pwd -P)/tmp"
[ ${#RH_TMP} -le 64 ] || { echo "run-headless: $RH_TMP is too long for GNUstep's sockets (64 bytes at most): use a shorter TRELLIS_GNUSTEP_HOME" >&2; exit 3; }
[ ! -L "$RH_TMP" ] || { echo "run-headless: $RH_TMP is a symlink" >&2; exit 3; }
# POSIX: owner-only. MSYS2 maps modes onto NTFS ACLs (or ignores them on a
# noacl mount), so on Windows the folder inherits the private home's ACL.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*) mkdir -p "$RH_TMP" ;;
  *) mkdir -p -m 700 "$RH_TMP" ;;
esac
[ -d "$RH_TMP" ] && [ ! -L "$RH_TMP" ] || { echo "run-headless: can't make $RH_TMP" >&2; exit 3; }
export TMPDIR="$RH_TMP"

# Windows (MSYS2): no X server to keep private. The GUI tools never order a
# window on screen in their headless modes (trellis-render draws into a
# bitmap; TrellisPreview --snapshot has no run loop), and trellis-render
# checks the settings isolation itself. Native programs get Windows paths,
# and GNUstep there takes its temporary directory from TEMP/TMP.
case "$(uname -s)" in
  MINGW*|MSYS*|CYGWIN*)
    # gnustep-base writes message-port names to the user's registry (HKCU)
    # on every launch, whatever the private home: run only as a dedicated
    # test user, named in TRELLIS_TEST_USER.
    tu=${TRELLIS_TEST_USER:-} me=${USERNAME:-}
    if [ -z "$tu" ] || [ "${tu,,}" != "${me,,}" ]; then
      echo "run-headless: on Windows, run as the dedicated test user named in TRELLIS_TEST_USER (set: ${TRELLIS_TEST_USER:-no}; running as: ${USERNAME:-unknown}): GNUstep writes to the user's registry" >&2
      exit 3
    fi
    # gnustep-base before fe1a93c (2026, #901), as in gnustep-cli's
    # toolchains, ignores GNUSTEP_HOME on Windows and takes the home from
    # HOMEDRIVE + HOMEPATH, else USERPROFILE (run 4 wrote to the real
    # profile's GNUstep folder). So all of them point at the private home.
    # trellis-render reads the real profile folder from the registry, not
    # from these, so its guard still sees the real one.
    # The shell's known folders (fontconfig asks for Local AppData) are
    # expanded from USERPROFILE too, and fail if the folders don't exist.
    mkdir -p "$PRIV/AppData/Local" "$PRIV/AppData/Roaming"
    GNUSTEP_HOME="$(cygpath -w "$PRIV")" HOME="$(cygpath -w "$PRIV")" USERPROFILE="$(cygpath -w "$PRIV")"
    TEMP="$(cygpath -w "$RH_TMP")" TMP="$(cygpath -w "$RH_TMP")"
    export GNUSTEP_HOME HOME USERPROFILE TEMP TMP GNUSTEP_NO_GDNC=1
    unset DISPLAY HOMEDRIVE HOMEPATH || true
    "$@"
    exit $?
    ;;
esac

command -v Xvfb >/dev/null || { echo "run-headless: Xvfb not installed" >&2; exit 3; }
for n in $(seq 90 120); do
  [ -e "/tmp/.X$n-lock" ] || { DISP=":$n"; break; }
done
[ -n "${DISP:-}" ] || { echo "run-headless: no free display" >&2; exit 3; }
Xvfb "$DISP" -screen 0 1600x1200x24 -nolisten tcp >/dev/null 2>&1 &
XPID=$!
trap 'kill $XPID 2>/dev/null || true' EXIT
for i in $(seq 1 50); do [ -e "/tmp/.X11-unix/X${DISP#:}" ] && break; sleep 0.1; done
export DISPLAY="$DISP"

# Don't start gdnc/gdomap in the background from a test.
export GNUSTEP_NO_GDNC=1
"$@"
