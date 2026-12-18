#!/bin/bash
# have-theme.sh [NAME]: exits 0 when the GNUstep theme NAME (default
# Adwaita) can be loaded (always on macOS, which doesn't use themes), 1
# when it isn't installed: in the private
# GNUSTEP_HOME, or the LOCAL, SYSTEM or NETWORK Themes folders. The checks
# that need Adwaita (APPEARANCE, PREVIEWEXPORT's dark scheme, the Adwaita
# run of SCROLLOVERLAY) then print an OK (skipped: ...) line instead of
# failing, so a host without the theme gets a green run.
# TRELLIS_REQUIRE_ADWAITA=1 makes a missing theme a failure again (exit 2),
# for a gate where it must be there (Adwaita only). Run from the repo root.
theme=${1:-Adwaita}
[ "$(uname)" = Darwin ] && exit 0
. scripts/env.sh >/dev/null 2>&1 || true
priv=${TRELLIS_GNUSTEP_HOME:-$HOME/.cache/trellis-gnustep-home}
for d in "$priv/GNUstep/Library/Themes" \
         "$(gnustep-config --variable=GNUSTEP_LOCAL_LIBRARY 2>/dev/null)/Themes" \
         "$(gnustep-config --variable=GNUSTEP_SYSTEM_LIBRARY 2>/dev/null)/Themes" \
         "$(gnustep-config --variable=GNUSTEP_NETWORK_LIBRARY 2>/dev/null)/Themes"; do
  [ -d "$d/$theme.theme" ] && exit 0
done
if [ "$theme" = Adwaita ] && [ "${TRELLIS_REQUIRE_ADWAITA:-0}" = 1 ]; then
  echo "FAIL Adwaita theme not installed, and TRELLIS_REQUIRE_ADWAITA=1" >&2
  exit 2
fi
exit 1
