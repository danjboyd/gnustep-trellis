#!/bin/sh
# make check: VERSION, GNUmakefile's VERSION line and the newest CHANGELOG
# heading must name the same version, so a release is never built with the
# previous one's library name (v0.14.2 shipped as libTrellis.so.0.14.1).
cd "$(dirname "$0")/.." || exit 1
v=$(tr -d ' \n' < VERSION)
m=$(sed -n 's/^VERSION = //p' GNUmakefile | head -1)
c=$(sed -n 's/^## \([0-9][0-9.]*\) .*/\1/p' CHANGELOG.md | head -1)
if [ "$v" = "$m" ] && [ "$v" = "$c" ]; then echo "VERSION OK ($v)"; exit 0; fi
echo "VERSION FAIL: VERSION=$v GNUmakefile=$m CHANGELOG=$c"; exit 1
