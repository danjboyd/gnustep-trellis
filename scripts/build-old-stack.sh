#!/bin/bash
# Builds GNUstep from its release tags into a folder of its own, beside the
# Trellis toolchain: by default base 1.31.1, gui 0.32.0 and back 0.32.0, the
# oldest ones Trellis supports, all together. No root. It takes libobjc2 and
# libdispatch from the toolchain there is, so only GNUstep differs.
#
#   scripts/build-old-stack.sh [PREFIX]       (~/opt/trellis-old-stack)
#   TRELLIS_TOOLCHAIN=PREFIX make check-gui   (in a clean checkout)
#
# BASE, GUI, BACK and MAKE_TAG name other tags; SRC is where the sources go,
# TOOLCHAIN the toolchain to take the runtime from, J how many jobs.
# GUI_PATCHES lists patches (absolute paths) to put on libs-gui, for a
# distribution's build of it; give that one a PREFIX of its own.
set -euo pipefail
PREFIX=$(realpath -m "${1:-$HOME/opt/trellis-old-stack}")
BASE=${BASE:-base-1_31_1} GUI=${GUI:-gui-0_32_0} BACK=${BACK:-back-0_32_0} MAKE_TAG=${MAKE_TAG:-make-2_9_3}
SRC=${SRC:-$PREFIX/src} J=${J:-$(nproc)}
TOOLCHAIN=$(realpath "${TOOLCHAIN:-$HOME/opt/trellis-toolchain}")
[ "$PREFIX" != "$TOOLCHAIN" ] || { echo "build-old-stack: PREFIX is the toolchain itself" >&2; exit 2; }
[ -e "$TOOLCHAIN/lib/libobjc.so" ] || { echo "build-old-stack: no libobjc2 in $TOOLCHAIN/lib" >&2; exit 2; }

# Nothing of a GNUstep this shell is set up for.
for v in $(env | sed -n 's/^\(GNUSTEP_[A-Z_]*\)=.*/\1/p'); do unset "$v"; done
unset LD_LIBRARY_PATH CPATH LIBRARY_PATH PKG_CONFIG_PATH

mkdir -p "$PREFIX/lib" "$SRC"
# The runtime alone: the toolchain's folders may hold its GNUstep's too.
[ -e "$PREFIX/include" ] || cp -rL "$TOOLCHAIN/include" "$PREFIX/include"
for f in "$TOOLCHAIN"/lib/lib{objc,dispatch,BlocksRuntime}*.so*; do cp -aL "$f" "$PREFIX/lib/"; done
export PATH="$PREFIX/bin:$PREFIX/GNUstep/System/Tools:/usr/local/bin:/usr/bin:/bin" LD_LIBRARY_PATH="$PREFIX/lib"
export CC=clang CXX=clang++ CPPFLAGS="-I$PREFIX/include" LDFLAGS="-L$PREFIX/lib -Wl,-rpath,$PREFIX/lib"
FLAGS=("CPPFLAGS=$CPPFLAGS" "LDFLAGS=$LDFLAGS")
# A libobjc2 built with libdispatch leaves blocks to its runtime, which
# gnustep-base's configure doesn't look for.
[ ! -e "$PREFIX/lib/libBlocksRuntime.so" ] || FLAGS+=("LIBS=-lBlocksRuntime")

get() {  # get REPO TAG FOLDER
  [ -d "$SRC/$3" ] || git -c advice.detachedHead=false clone -q --depth 1 --branch "$2" "https://github.com/gnustep/$1.git" "$SRC/$3"
  echo "== $1 $2 $(git -C "$SRC/$3" rev-parse HEAD)"
}
get tools-make "$MAKE_TAG" make
cd "$SRC/make"
./configure --with-library-combo=ng-gnu-gnu --enable-objc-arc --enable-native-objc-exceptions --with-layout=gnustep \
            --prefix="$PREFIX/GNUstep" "${FLAGS[@]}" > "$SRC/make.log" 2>&1
make install >> "$SRC/make.log" 2>&1
set +u; . "$PREFIX/GNUstep/System/Library/Makefiles/GNUstep.sh"; set -u
for part in "libs-base $BASE base" "libs-gui $GUI gui" "libs-back $BACK back"; do
  read -r repo tag dir <<< "$part"
  get "$repo" "$tag" "$dir"
  cd "$SRC/$dir"
  # GUI_PATCHES="a.patch b.patch": applied to libs-gui, for a distribution's build of it.
  if [ "$dir" = gui ]; then
    for p in ${GUI_PATCHES:-}; do
      git apply --reverse --check "$p" 2>/dev/null || git apply "$p"
      echo "   with $(basename "$p")"
    done
  fi
  extra=(); [ "$dir" != back ] || extra=(--enable-graphics=cairo)
  ./configure "${extra[@]}" "${FLAGS[@]}" > "$SRC/$dir.log" 2>&1 || { tail -20 "$SRC/$dir.log"; exit 1; }
  make -j"$J" >> "$SRC/$dir.log" 2>&1 || { grep -m5 "error:" "$SRC/$dir.log"; tail -5 "$SRC/$dir.log"; exit 1; }
  make install >> "$SRC/$dir.log" 2>&1
done
echo "== done: TRELLIS_TOOLCHAIN=$PREFIX"
