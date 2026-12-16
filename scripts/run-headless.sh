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
# mkdir -m chmods what it creates, which MSYS2 refuses on Windows (the
# first render failed there; later ones found the folder): create, then
# tighten where the filesystem allows it.
mkdir -p "$RH_TMP" && { chmod 700 "$RH_TMP" 2>/dev/null || true; }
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
    GNUSTEP_HOME="$(cygpath -w "$PRIV")" HOME="$(cygpath -w "$PRIV")"
    TEMP="$(cygpath -w "$RH_TMP")" TMP="$(cygpath -w "$RH_TMP")"
    export GNUSTEP_HOME HOME TEMP TMP GNUSTEP_NO_GDNC=1
    unset DISPLAY || true
    "$@"
    exit $?
    ;;
esac

# Older gnustep-base (Debian 13's 1.31.1) ignores GNUSTEP_HOME and HOME and
# takes the home from the password file, so the user domain would be the
# real ~/GNUstep. Give it a private copy of the active GNUstep.conf whose
# user folders are absolute paths in the private home, and no per-user
# config file. Newer gnustep-base finds the same folders either way.
# (GNUstep.sh unsets GNUSTEP_CONFIG_FILE once read: ask gnustep-config.)
RH_CONF=${GNUSTEP_CONFIG_FILE:-$(gnustep-config --variable=GNUSTEP_CONFIG_FILE 2>/dev/null || true)}
if [ -n "$RH_CONF" ] && [ -f "$RH_CONF" ]; then
  RH_DOM="$(cd "$PRIV" && pwd -P)/GNUstep"
  {
    grep -vE '^[[:space:]]*GNUSTEP_USER_(DIR_[A-Z_]+|DEFAULTS_DIR|CONFIG_FILE)=' "$RH_CONF"
    echo "GNUSTEP_USER_CONFIG_FILE="
    echo "GNUSTEP_USER_DEFAULTS_DIR=$RH_DOM/Defaults"
    echo "GNUSTEP_USER_DIR_APPS=$RH_DOM/Applications"
    echo "GNUSTEP_USER_DIR_ADMIN_APPS=$RH_DOM/Applications/Admin"
    echo "GNUSTEP_USER_DIR_WEB_APPS=$RH_DOM/Library/WebApplications"
    echo "GNUSTEP_USER_DIR_TOOLS=$RH_DOM/Tools"
    echo "GNUSTEP_USER_DIR_ADMIN_TOOLS=$RH_DOM/Tools/Admin"
    echo "GNUSTEP_USER_DIR_LIBRARY=$RH_DOM/Library"
    echo "GNUSTEP_USER_DIR_HEADERS=$RH_DOM/Library/Headers"
    echo "GNUSTEP_USER_DIR_LIBRARIES=$RH_DOM/Library/Libraries"
    echo "GNUSTEP_USER_DIR_RESOURCES=$RH_DOM/Library/Tools/Resources"
    echo "GNUSTEP_USER_DIR_DOC=$RH_DOM/Library/Documentation"
    echo "GNUSTEP_USER_DIR_DOC_MAN=$RH_DOM/Library/Documentation/man"
    echo "GNUSTEP_USER_DIR_DOC_INFO=$RH_DOM/Library/Documentation/info"
  } > "$PRIV/GNUstep.conf"
  # gnustep-base ignores a config file anyone else can write.
  chmod 600 "$PRIV/GNUstep.conf"
  export GNUSTEP_CONFIG_FILE="$(cd "$PRIV" && pwd -P)/GNUstep.conf"
fi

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
