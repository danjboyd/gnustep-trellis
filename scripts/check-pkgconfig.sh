#!/bin/bash
# make install into a scratch DESTDIR, then build and run a small program
# with only pkg-config's flags for trellis (as a CMake build would).
#   scripts/check-pkgconfig.sh      (after make, in a GNUstep environment)
set -euo pipefail
HERE=$(cd "$(dirname "$0")/.." && pwd)
T=$(mktemp -d "${TMPDIR:-/tmp}/trpc.XXXXXX")
trap 'rm -rf "$T"' EXIT   # its own scratch folder only
make -C "$HERE" -s install DESTDIR="$T/root" >/dev/null
PC=$(find "$T/root" -name trellis.pc -path '*pkgconfig*' | head -1)
[ -n "$PC" ] || { echo "PKGCONFIG FAIL: no trellis.pc installed"; exit 1; }
PCDIR=$(dirname "$PC")
# The .pc names the real prefix; point it at the scratch root for this check.
LIBDIR=${PCDIR%/pkgconfig}; LIBDIR=${LIBDIR#$T/root}
HDRS=$(grep -o -- "-I[^ ]*/Trellis" "$PCDIR/trellis-engine.pc" | head -1 | sed 's|^-I||; s|/Trellis$||')
# Scratch paths in front; the installed ones stay (the toolchain's own
# headers may share that folder).
for f in "$PCDIR"/*.pc; do sed -i "s|^Cflags:|Cflags: -I$T/root$HDRS -I$T/root$HDRS/Trellis|; s|^Libs:|Libs: -L$T/root$LIBDIR|" "$f"; done
export PKG_CONFIG_PATH="$PCDIR"
# pkgconf leaves out a -L that's in LIBRARY_PATH (scripts/env.sh puts the
# toolchain's lib there), and -lobjc then finds the system's GCC runtime.
export PKG_CONFIG_ALLOW_SYSTEM_LIBS=1
pkg-config --exists trellis || { echo "PKGCONFIG FAIL: pkg-config can't read trellis.pc"; exit 1; }
echo "     version $(pkg-config --modversion trellis)"
cat > "$T/p.m" <<'OBJC'
#import <Trellis/TrellisEngine.h>
#import <Trellis/TRBoxView.h>
int main(void)
{
  @autoreleasepool
    {
      TRNode *n = [TRNode new];
      printf("%s\n", n && [TRBoxView class] ? "PKGCONFIG OK" : "PKGCONFIG FAIL: classes missing");
    }
  return 0;
}
OBJC
# shellcheck disable=SC2046
clang "$T/p.m" -o "$T/p" $(pkg-config --cflags --libs trellis)
LIB=$(dirname "$(find "$T/root" -name 'libTrellis.so*' | head -1)")
LD_LIBRARY_PATH="$LIB:${LD_LIBRARY_PATH:-}" "$T/p"
