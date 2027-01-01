#!/bin/bash
# Before a release (GNUstep): is a resize step slower than in the release
# before? Builds that release's tag in a scratch folder and this checkout
# here, and times Tests/Speed/resize-step.m with each, turn about in one
# run, so the machine's speed and load fall on both. Prints the middle of
# the runs for a <scroll> with scrollbar="auto" and "always", and fails
# when this checkout takes more than 1.05 times as long.
#
#   scripts/speed-against-release.sh [TAG]      (default: the newest release
#                                                tag before this commit)
#   RUNS=15 LIMIT=1.05                           about two minutes
#
# Not part of make check: a machine busy with something else can still
# upset it. Run it alone, and again before believing a small excess.
set -u
cd "$(dirname "$0")/.." || exit 2
ROOT=$PWD RUNS=${RUNS:-15} LIMIT=${LIMIT:-1.05}
TAG=${1:-$(git describe --tags --abbrev=0 --match 'v[0-9]*' HEAD^ 2>/dev/null)}
[ -n "$TAG" ] && git rev-parse -q --verify "$TAG^{commit}" > /dev/null || { echo "SPEEDRELEASE FAIL: no release tag to compare with"; exit 2; }
. scripts/env.sh
W=$(mktemp -d "${TMPDIR:-/tmp}/trellis-speed.XXXXXX") || exit 2
trap 'git worktree remove --force "$W/old" 2>/dev/null; rm -rf "$W"' EXIT
git worktree add -q --detach "$W/old" "$TAG" || exit 2

build() { # FOLDER NAME: its library, and the program linked with it
  make -C "$1" -j"$(nproc)" > "$W/$2.log" 2>&1 || { echo "SPEEDRELEASE FAIL: $2 doesn't build"; tail -5 "$W/$2.log"; exit 2; }
  mkdir -p "$W/$2.lib"
  cp -a "$1"/obj/libTrellis*.so* "$W/$2.lib/" || exit 2
  ${CC:-clang} $(gnustep-config --objc-flags) -fobjc-arc -fblocks -I"$1/Source/View" -I"$1/Source/Engine" \
    Tests/Speed/resize-step.m -o "$W/$2.step" -L"$W/$2.lib" -lTrellis -lTrellisEngine $(gnustep-config --gui-libs) \
    > "$W/$2.log" 2>&1 || { echo "SPEEDRELEASE FAIL: the program doesn't build with $2"; tail -5 "$W/$2.log"; exit 2; }
}
build "$W/old" old
build "$ROOT" new

LIBS=${LD_LIBRARY_PATH:-}
one() { # NAME BAR
  LD_LIBRARY_PATH="$W/$1.lib:$LIBS" scripts/run-headless.sh "$W/$1.step" "$2" 2>/dev/null | grep -E '^[0-9.]+$' >> "$W/$1.$2"
}
for ((i = 0; i < RUNS; i++)); do
  for bar in auto always; do one old $bar; one new $bar; done
done

middle() { sort -n "$W/$1" | awk '{ a[NR] = $1 } END { print a[int((NR + 1) / 2)] }'; }
status=0
echo "a 20 pt resize step of 300 chat entries, the middle of $RUNS runs, CPU ms:"
for bar in auto always; do
  for n in old new; do
    [ "$(wc -l < "$W/$n.$bar")" -eq "$RUNS" ] || { echo "SPEEDRELEASE FAIL: $n.$bar: a run gave no time"; exit 2; }
  done
  o=$(middle old.$bar) n=$(middle new.$bar)
  awk -v b=$bar -v t="$TAG" -v o="$o" -v n="$n" -v l="$LIMIT" 'BEGIN {
    printf "  scrollbar=%-7s %s %6.2f, this checkout %6.2f: %.3f times\n", b, t, o, n, n / o; exit n / o > l }' || status=1
done
[ $status -eq 0 ] && echo "SPEEDRELEASE OK" || echo "SPEEDRELEASE FAIL: more than $LIMIT times $TAG"
exit $status
